import AppKit
import Combine
import Network
import UniformTypeIdentifiers
import WebKit

/// Shows a JSON Canvas (.canvas) file on a pan/zoom surface: HTML file nodes are
/// live frames, .md and text nodes rendered cards. The canvas JSON is the
/// document's text, so autosave, disk reload and conflicts work as for markdown;
/// the page posts the updated JSON when a frame is moved or resized.
@MainActor
final class CanvasController: NSObject, DocumentViewController, WKNavigationDelegate, WKScriptMessageHandler {
    let webView: EditorWebView
    private let document: OpenDocument
    private let messageProxy = WeakMessageHandler()
    private var shadeSubscription: AnyCancellable?
    private var appearanceObservation: NSKeyValueObservation?
    private(set) var isReady = false
    var onReady: (() -> Void)?

    /// The dev server's host, which the canvas page has as its own (load()); nil: a file page.
    private var pageHost: String?
    /// The load started here, until WebKit asks about it: the only one the board's page makes.
    private var ownLoad: URL?
    /// What the page keeps while it moves to another host (moveToLiveHost()).
    private var movingState: String?
    private var isMoving = false
    /// The host's cookies as they were when the live frame now entered was entered.
    private var entryCookies: Task<Set<Int>, Never>?
    /// The moment the look after leaving a live frame waits, cut short when another is entered.
    private var lookDelay: Task<Void, Never>?
    /// The board's sign-in window, while it's open.
    private(set) var signInWindow: SignInWindow?

    /// Nothing loads until the offline rules are installed.
    private var isOffline = false
    /// Modification dates of the files the nodes point at, as the page last got them.
    private var fileDates: [String: Date] = [:]
    /// Element inserts, duplicates and deletes, newest last: each file's text before and after.
    private var structureEdits: [(path: String, before: String, after: String)] = []
    /// Modification date of tokens.css as the page last got the tokens.
    private var tokensDate: Date?
    /// The last selection written to .design/selection.json, without its date.
    private var lastSelection: String?
    /// .design/annotations.json, which remembers when it was last read: an agent's change shows at once.
    private var annotationsFile: AnnotationsFile?
    /// The panel's DESIGN.md, MOTION.md, motion.js and AGENTS.md as last sent: names and dates.
    private var docsStamp = ""
    /// The browsers' front-tab URLs as last sent to the page.
    private var browsing: [String] = []
    /// referencedFiles() for the canvas text it was worked out from.
    private var referenced: (text: String, files: Set<String>)?
    private lazy var snapshotter: FrameSnapshotter = {
        let snapshotter = FrameSnapshotter()
        snapshotter.onSnapshots = { [weak self] pictures in
            let list = pictures.map { ["path": $0.job.path, "width": $0.job.width, "height": $0.job.height, "file": $0.file, "page": $0.page] as [String: Any] }
            let json = String(data: try! JSONSerialization.data(withJSONObject: list), encoding: .utf8)!
            self?.webView.evaluateJavaScript("window.setSnapshots(\(json))")
        }
        return snapshotter
    }()

    private var folderURL: URL? { document.url?.deletingLastPathComponent() }

    /// The files sidebar's click: shows the file's frame if it's on this board.
    func showFile(_ url: URL, then done: @escaping (Bool) -> Void) {
        webView.evaluateJavaScript("window.showFile(\(jsonString(url.standardizedFileURL.path)))") { result, _ in
            done(result as? Bool == true)
        }
    }

    /// `likeit show`: the frame for `url`, or the node `node`, once the board is on screen.
    private var pendingShow: (url: URL?, node: String?)?
    func show(_ url: URL?, node: String?) {
        guard isReady else { return pendingShow = (url, node) }
        let args = [url?.standardizedFileURL.path, node].map { $0.map(jsonString) ?? "null" } + ["true"]
        webView.evaluateJavaScript("window.showFile(\(args.joined(separator: ", ")))")
    }

    init(document: OpenDocument) {
        self.document = document
        // Handlers before WKWebView(configuration:): the web view copies its configuration.
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalFileSchemeHandler(), forURLScheme: "mdfile")
        for name in ["canvasReady", "contentChanged", "openFile", "openLink", "toggleTask", "editFrame", "editStructure",
                     "frameSelection", "annotation", "copyText", "copyAll", "snapshots", "liveFrame", "signIn"] {
            config.userContentController.add(messageProxy, name: name)
        }
        webView = EditorWebView(frame: .zero, configuration: config)
        // Safari's Web Inspector, to measure a board: defaults write com.mathiasbang.likeit webInspector -bool true
        webView.isInspectable = UserDefaults.standard.bool(forKey: "webInspector")
        super.init()
        messageProxy.target = self
        config.userContentController.addScriptMessageHandler(ServerProbe(), contentWorld: .page, name: "serverUp")
        webView.navigationDelegate = self
        webView.fileURL = { [document] in document.url }
        webView.copyReference = { [weak self] _ in self?.copyReference() }
        webView.fileDrop = { [weak self] files, point in self?.drop(files, at: point) ?? false }
        document.onReload = { [weak self] in self?.sendCanvas() }
        document.onDiskCheck = { [weak self] in self?.reloadChangedFiles() }

        // The frames are always light, whatever the app is in: the web view's appearance is what
        // they see as prefers-color-scheme. The canvas page around them follows the app, live.
        webView.appearance = NSAppearance(named: .aqua)
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.webView.evaluateJavaScript("document.documentElement.dataset.appTheme = '\(PreviewRuntime.appTheme)'")
            }
        }

        // The board's background changes in place: no reload, the frames keep their state.
        shadeSubscription = BoardDefaults.shared.$lightShade.combineLatest(BoardDefaults.shared.$darkShade)
            .receive(on: RunLoop.main)
            .sink { [weak self] light, dark in self?.applyShade(light: light, dark: dark) }

        PreviewRuntime.blockNetwork(config.userContentController, allowLocalhost: true) { [weak self] installed in
            guard let self else { return }
            isOffline = installed
            if installed {
                load()
            } else {
                // Fail closed: without the rules the frames could reach the network.
                ownLoad = URL(string: "about:blank")
                webView.loadHTMLString(
                    "<meta name=color-scheme content='light dark'><p style='font: 16px system-ui; padding: 32px'>This canvas can't be shown because network blocking couldn't be turned on.</p>",
                    baseURL: nil
                )
                markReady()
            }
        }
    }

    private func applyShade(light: String, dark: String) {
        webView.evaluateJavaScript(
            "document.documentElement.style.setProperty('--board-light', '\(light)');" +
            "document.documentElement.style.setProperty('--board-dark', '\(dark)')"
        )
    }

    private func load() {
        guard isOffline else { return }
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        // Into every frame: the canvas page gets the tokens, the frames tokens,
        // mdTheme and Chart.js, exactly like an opened .html file.
        controller.addUserScript(WKUserScript(
            source: PreviewRuntime.script(canvas: true),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        let webDir = Bundle.module.url(forResource: "Web", withExtension: nil)!
        pageHost = liveHost
        entryCookies = nil
        guard let pageHost else {
            ownLoad = webDir.appendingPathComponent("canvas.html")
            webView.loadFileURL(ownLoad!, allowingReadAccessTo: webDir)
            return
        }
        // With live frames, to WebKit the page is on the dev server's host, so the app in a live
        // frame is first party: its session cookies are kept and sent, as in a browser tab. In a
        // file page they were third party and dropped. Nothing is fetched from this address
        // (WebKit never loads port 1): the page, its script and its style are read from disk.
        let base = "mdfile" + webDir.absoluteString.dropFirst("file".count)
        let html = try! String(contentsOf: webDir.appendingPathComponent("canvas.html"), encoding: .utf8)
            .replacingOccurrences(of: "<head>", with: "<head>\n  <base href=\"\(base)\">")
        ownLoad = URL(string: "http://\(pageHost):1/canvas.html")
        webView.loadSimulatedRequest(URLRequest(url: ownLoad!), responseHTML: html)
    }

    /// Where the page must be for its live frames; nil without any. 127.0.0.1 when every one
    /// is on it, else localhost: cookies go by host. Live as isLive() in canvas.js has it.
    private var liveHost: String? {
        let text = document.text
        // Also stored on a hit, as in hasLiveFrames.
        let host = hostCache.flatMap { $0.text == text ? $0 : nil }.map(\.host) ?? Self.liveHost(in: text)
        hostCache = (text, host)
        return host
    }

    private var hostCache: (text: String, host: String?)?

    private static func liveHost(in text: String) -> String? {
        guard let data = text.data(using: .utf8),
              let canvas = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = canvas["nodes"] as? [[String: Any]] else { return nil }
        let hosts = nodes.compactMap { node -> Substring? in
            guard node["type"] as? String == "link", let url = node["url"] as? String else { return nil }
            return devServerHost(url)
        }
        if hosts.isEmpty { return nil }
        return hosts.allSatisfy { $0 == "127.0.0.1" } ? "127.0.0.1" : "localhost"
    }

    /// Whether anything listens at a dev server's address. Only a connection, no request, so
    /// nothing compiles or is logged there; a busy server still counts.
    static func isListening(at address: String) async -> Bool {
        guard devServerHost(address) != nil, let url = URL(string: address), let host = url.host(),
              let port = url.port.flatMap(UInt16.init(exactly:)).flatMap(NWEndpoint.Port.init(rawValue:)) else { return false }
        let connection = NWConnection(host: .init(host), port: port, using: .tcp)
        defer { connection.cancel() }
        let states = AsyncStream<Bool> { answers in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: answers.yield(true)
                // Refused: it would wait for the network to change.
                case .waiting, .failed: answers.yield(false)
                default: return
                }
                answers.finish()
            }
        }
        connection.start(queue: .global())
        for await up in states { return up }
        return false
    }

    /// localhost or 127.0.0.1 for an address a live frame can have.
    private static func devServerHost(_ url: String) -> Substring? {
        url.firstMatch(of: #/^https?://(localhost|127\.0\.0\.1):\d+(/|$)/#)?.1
    }

    /// The first live frame came, or they're all on this Mac's other name now: the page moves
    /// to their host, keeping the view, selection and undo. While a frame is entered or
    /// something is being written it stays, and the disk check asks again. Without live
    /// frames it stays where it is.
    private func moveToLiveHost() {
        guard isReady, !isMoving, let host = liveHost, host != pageHost else { return }
        isMoving = true
        webView.evaluateJavaScript("window.keepState()") { [weak self] result, _ in
            guard let self else { return }
            guard let state = result as? String else { return isMoving = false }
            movingState = state
            isReady = false
            load()
        }
    }

    /// A hash for each of the host's cookies, to tell whether any changed. Only compared, in
    /// memory: values are never logged, stored or sent.
    private func cookieMarks(_ host: String) async -> Set<Int> {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        // A cookie set with Domain=localhost is kept as .localhost.
        return Set(cookies.filter { $0.domain == host || $0.domain == ".\(host)" }
            .map { [$0.name, $0.path, $0.value].hashValue })
    }

    /// A live frame was left, entered, or both at once. Cookies that changed while it was
    /// entered are a sign-in or a sign-out: the other frames on the host load again.
    private func liveFrameChanged(left: String?, entered: Bool) {
        guard let pageHost else { return }
        // Another frame may be one to reload: look at once, before anything is typed in it.
        if entered { lookDelay?.cancel() }
        if let left, let before = entryCookies {
            // Esc can come before the sign-in's answer: one look, a moment later.
            let delay = entered ? nil : Task { _ = try? await Task.sleep(for: .seconds(1)) }
            lookDelay = delay
            Task { [weak self] in
                await delay?.value
                let before = await before.value
                guard let self, await cookieMarks(pageHost) != before else { return }
                _ = try? await webView.evaluateJavaScript("window.reloadLive(\(jsonString(pageHost)), \(jsonString(left))); null")
            }
        }
        entryCookies = entered ? Task { await cookieMarks(pageHost) } : nil
    }

    /// Only for the board's own "Sign in…": the message comes from the canvas page, never a
    /// frame, and only a dev server's address is opened.
    private func signIn(at address: String) {
        guard Self.devServerHost(address) != nil, let url = URL(string: address) else { return }
        if let window = signInWindow {
            // Another page of the same app: the window stays where the user is in it.
            if !window.failed, SignInWindow.host(of: window.url) == SignInWindow.host(of: url) { return window.show() }
            window.close()
        }
        let window = SignInWindow(url: url, frames: webView.configuration.websiteDataStore, over: webView.window)
        window.onClose = { [weak self] in self?.signInWindow = nil }
        // Always, whatever the cookies say: a new sign-in can use the names that were there.
        window.onReturn = { [weak self] in
            self?.webView.evaluateJavaScript("window.reloadLive(\(jsonString(url.host() ?? "")), null)")
        }
        signInWindow = window
    }

    /// The tab closed: its sign-in window goes with it. Its cookies still come back.
    func close() {
        signInWindow?.onReturn = nil
        signInWindow?.close()
        signInWindow = nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        load()
    }

    // MARK: - Page state

    /// The whole canvas, plus what the page can't read itself: file dates (to
    /// bust caches) and the text of .md nodes.
    private func sendCanvas() {
        // While the page is on its way to another host, canvasReady sends the text.
        guard movingState == nil || !isMoving, let url = document.url, let folderURL else { return }
        fileDates = [:]
        var files: [String: Any] = [:]
        for path in referencedFiles() {
            let date = contentDate(path)
            fileDates[path] = date
            files[path] = fileInfo(path, date)
        }
        tokensDate = tokensModificationDate()
        var payload: [String: Any] = [
            "text": document.text, "path": url.path, "folder": folderURL.path, "files": files,
            "tokens": Self.tokens(in: tokensCSS()),
            "annotations": readAnnotations(),
            "docs": docs(),
        ]
        if hasLiveFrames { payload["devServer"] = devServer(from: folderURL) }
        let json = String(data: try! JSONSerialization.data(withJSONObject: payload), encoding: .utf8)!
        // Only a send to the new page takes the state: one still on its way to the old page mustn't.
        let moved = movingState != nil
        webView.evaluateJavaScript("window.setCanvas(\(json))") { [weak self] _, _ in
            guard let self else { return }
            if moved, let state = movingState {
                movingState = nil
                webView.evaluateJavaScript("window.restoreState(\(state))")
            }
            markReady()
            sendOtherNotes()
            moveToLiveHost()
            if let pending = pendingShow {
                pendingShow = nil
                show(pending.url, node: pending.node)
            }
        }
    }

    /// The host shows the web view only once it has something to show.
    private func markReady() {
        guard !isReady else { return }
        isReady = true
        onReady?()
        onReady = nil
    }

    /// Reloads only the frames whose file changed since the page got it.
    private func reloadChangedFiles() {
        guard isReady else { return }
        moveToLiveHost()
        // Frames link tokens.css, so a change to it resends the tokens and reloads every frame.
        if tokensModificationDate() != tokensDate {
            sendCanvas()
            for path in referencedFiles() where Self.isHTML(path) { reloadFrame(path) }
            return
        }
        // Only the board in front asks: the question costs the browsers a round trip.
        // And only while its window can be seen. Occlusion, not focus: the highlight is for
        // someone working in the browser with the board visible beside it.
        if AppModel.shared.session.activeDoc === document, hasLiveFrames,
           webView.window?.occlusionState.contains(.visible) == true {
            let urls = BrowserTabs.frontURLs()
            if urls != browsing {
                browsing = urls
                let json = String(data: try! JSONSerialization.data(withJSONObject: urls), encoding: .utf8)!
                webView.evaluateJavaScript("window.setBrowsing(\(json))")
            }
        }
        if docsFiles().stamp != docsStamp {
            let json = String(data: try! JSONSerialization.data(withJSONObject: docs()), encoding: .utf8)!
            webView.evaluateJavaScript("window.setDocs(\(json))")
        }
        if annotations?.changedOnDisk() == true { sendAnnotations() }
        for path in referencedFiles() {
            let date = contentDate(path)
            guard date != fileDates[path] ?? nil else { continue }
            // Changed outside the app: an .html frame takes the new text in place.
            reloadFrame(path, inPlace: true)
        }
    }

    /// Local pages an HTML file shows in an <iframe> (a screen inside a screen), by the
    /// file's date: a change to one of them is a change to the frame.
    private var embedded: [String: (date: Date?, paths: [String])] = [:]
    private static let iframeSrc = try! NSRegularExpression(pattern: #"<iframe\b[^>]*\bsrc=["']([^"'#?:]+)"#, options: .caseInsensitive)

    /// A file's date, or for an HTML file the latest of it and the pages it embeds.
    private func contentDate(_ path: String) -> Date? {
        let url = URL(fileURLWithPath: path)
        let date = OpenDocument.modificationDate(url)
        guard Self.isHTML(path) else { return date }
        // A missing file has no date, so compare with the entry, not just its date: nil == nil.
        if embedded[path].map({ $0.date != date }) ?? true {
            let html = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let paths = Self.iframeSrc.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap {
                Range($0.range(at: 1), in: html).map {
                    url.deletingLastPathComponent().appendingPathComponent(String(html[$0]).removingPercentEncoding ?? "").standardizedFileURL.path
                }
            }
            embedded[path] = (date, paths)
        }
        return ([date] + embedded[path]!.paths.map { OpenDocument.modificationDate(URL(fileURLWithPath: $0)) })
            .compactMap { $0 }.max()
    }

    private func fileInfo(_ path: String, _ date: Date?, html: Bool = false) -> [String: Any] {
        var info: [String: Any] = ["version": date.map { Int($0.timeIntervalSince1970 * 1000) } ?? 0]
        if Self.isHTML(path) {
            // Missing or empty: the agent is about to write it, the board shows a skeleton.
            let text = try? String(contentsOfFile: path, encoding: .utf8)
            if text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true { info["empty"] = true }
            else if html { info["text"] = text }
        }
        if path.lowercased().hasSuffix(".md"), let text = try? String(contentsOfFile: path, encoding: .utf8) {
            info["text"] = text
        }
        return info
    }

    /// Absolute paths of the canvas's file nodes. Paths are relative to the
    /// .canvas file's folder (or absolute).
    private func referencedFiles() -> Set<String> {
        let text = document.text
        if let referenced, referenced.text == text { return referenced.files }
        guard let folderURL,
              let data = text.data(using: .utf8),
              let canvas = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = canvas["nodes"] as? [[String: Any]] else { return [] }
        let files = Set(nodes.compactMap { node -> String? in
            guard node["type"] as? String == "file", let file = node["file"] as? String else { return nil }
            return resolve(file, in: folderURL).path
        })
        referenced = (text, files)
        return files
    }

    /// Same rules as resolve() in canvas.js, so both sides agree on the path.
    private func resolve(_ path: String, in folder: URL) -> URL {
        path.hasPrefix("/")
            ? URL(fileURLWithPath: path).standardizedFileURL
            : URL(fileURLWithPath: path, relativeTo: folder).standardizedFileURL
    }

    // MARK: - Messages

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // Frames run the user's HTML; only the canvas page itself may talk to Swift.
        guard message.frameInfo.isMainFrame else { return }
        switch message.name {
        case "canvasReady":
            // A new page has no highlight yet: send the front tabs again.
            browsing = []
            isMoving = false
            applyShade(light: BoardDefaults.shared.lightShade, dark: BoardDefaults.shared.darkShade)
            sendCanvas()
        case "contentChanged":
            guard let text = message.body as? String else { return }
            document.textChanged(text)
            moveToLiveHost()
        case "openFile":
            guard let path = message.body as? String else { return }
            openFile(URL(fileURLWithPath: path))
        case "openLink":
            guard let raw = message.body as? String, let url = URL(string: raw),
                  ["http", "https", "mailto"].contains(url.scheme ?? "") else { return }
            NSWorkspace.shared.open(url)
        case "toggleTask":
            guard let body = message.body as? [String: Any], let path = body["path"] as? String,
                  let index = body["index"] as? Int, let checked = body["checked"] as? Bool else { return }
            toggleTask(in: path, index: index, checked: checked)
        case "editFrame":
            guard let body = message.body as? [String: Any] else { return }
            editFrame(body)
        case "editStructure":
            guard let body = message.body as? [String: Any] else { return }
            editStructure(body)
        case "frameSelection":
            guard let body = message.body as? [String: Any] else { return }
            writeSelection(body)
        case "annotation":
            guard let body = message.body as? [String: Any] else { return }
            applyAnnotation(body)
        case "snapshots":
            guard let list = message.body as? [[String: Any]], let folderURL else { return }
            let files = referencedFiles()
            // A picture shows the file with its tokens, in the app's accent. "light" is from when a board
            // had a theme of its own: it keeps the pictures' names.
            let date = { (date: Date?) in date.map { String($0.timeIntervalSince1970) } ?? "-" }
            let theme = ThemeSettings.shared.cssVariables.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            let shared = [date(tokensModificationDate())] + theme + ["light"]
            let jobs = list.compactMap { item -> (job: FrameSnapshotter.Job, stamp: String)? in
                guard let path = item["path"] as? String, let width = item["width"] as? Int, let height = item["height"] as? Int,
                      width > 0, height > 0, Self.isHTML(path), files.contains(path) else { return nil }
                let stamp = ([date(contentDate(path))] + shared).joined(separator: "|")
                return (.init(path: path, width: width, height: height), stamp)
            }
            snapshotter.want(jobs, in: folderURL.appendingPathComponent(".design/snapshots"))
        case "liveFrame":
            guard let body = message.body as? [String: Any] else { return }
            liveFrameChanged(left: body["left"] as? String, entered: body["entered"] is String)
        case "signIn":
            if let address = message.body as? String { signIn(at: address) }
        case "copyAll":
            if let folderURL { PreviewNotes.copyAll(folder: folderURL) }
        case "copyText":
            guard let body = message.body as? [String: Any], var text = body["text"] as? String else { return }
            if body["agent"] as? Bool == true { text = AgentModels.shared.appendModelLine(to: text) }
            AppModel.shared.copy(text, toast: body["toast"] as? String ?? "Copied")
        default:
            break
        }
    }

    /// Ticks the index-th task item of a .md card's file. Only files the canvas
    /// points at; the card reloads from disk on the next check.
    private func toggleTask(in path: String, index: Int, checked: Bool) {
        guard path.lowercased().hasSuffix(".md"), referencedFiles().contains(path),
              let text = try? String(contentsOfFile: path, encoding: .utf8),
              let updated = Self.settingTask(index, checked: checked, in: text) else {
            reloadChangedFiles()
            return
        }
        do {
            try updated.write(toFile: path, atomically: true, encoding: .utf8)
        } catch {
            AppModel.shared.session.showToast("Couldn't save \((path as NSString).lastPathComponent)")
        }
        reloadChangedFiles()
    }

    /// Writes one panel or text edit into a frame's file, for a file the canvas
    /// points at. The frame already shows the change, so its date is recorded and
    /// it doesn't reload. An edit that can't be applied reloads the frame instead,
    /// which drops the change the page showed.
    private func editFrame(_ body: [String: Any]) {
        guard let path = body["path"] as? String, let id = body["id"] as? String,
              referencedFiles().contains(path), Self.isHTML(path) else { return }
        let name = (path as NSString).lastPathComponent
        guard let source = try? String(contentsOfFile: path, encoding: .utf8) else {
            reloadFrame(path)
            return
        }
        var updated: String?
        if let text = body["text"] as? String {
            updated = HTMLSourcePatch.setText(in: source, id: id, text: text)
            if updated == nil { AppModel.shared.session.showToast("Couldn't change the text of \(id) in \(name)") }
        } else if let style = body["style"] as? [String: Any] {
            // NSNull (a removed property) reads as nil, which removes it.
            updated = style.keys.sorted().reduce(source as String?) { result, prop in
                result.flatMap { HTMLSourcePatch.setStyle(in: $0, id: id, prop: prop, value: style[prop] as? String) }
            }
            if updated == nil { AppModel.shared.session.showToast("Couldn't find \(id) in \(name)") }
        }
        guard let updated else {
            reloadFrame(path)
            return
        }
        if updated != source {
            do {
                try updated.write(toFile: path, atomically: true, encoding: .utf8)
            } catch {
                AppModel.shared.session.showToast("Couldn't save \(name)")
                reloadFrame(path)
                return
            }
        }
        fileDates[path] = contentDate(path)
    }

    /// Inserts, duplicates or deletes an element in a frame's file. The frame takes the
    /// new text in place, and the new element is selected. Undo writes the old text back,
    /// as long as nobody changed the file since.
    private func editStructure(_ body: [String: Any]) {
        guard let path = body["path"] as? String, let action = body["action"] as? String,
              referencedFiles().contains(path), Self.isHTML(path),
              let source = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let name = (path as NSString).lastPathComponent
        let id = body["id"] as? String ?? ""
        var result: (source: String, id: String?)?
        switch action {
        case "remove":
            result = HTMLSourcePatch.remove(in: source, id: id).map { ($0, body["select"] as? String) }
        case "duplicate":
            result = HTMLSourcePatch.duplicate(in: source, id: id).map { ($0.source, $0.id) }
        case "insert":
            guard let element = newElement(body["kind"] as? String ?? "", for: path) else { return }
            result = HTMLSourcePatch.insert(in: source, id: id, html: element.html, base: element.base).map { ($0.source, $0.id) }
        case "undo":
            guard let index = structureEdits.lastIndex(where: { $0.path == path }) else { return }
            let edit = structureEdits.remove(at: index)
            guard edit.after == source else {
                AppModel.shared.session.showToast("\(name) changed since, so it can't be undone")
                return
            }
            result = (edit.before, nil)
        default:
            return
        }
        guard let result else {
            AppModel.shared.session.showToast("Couldn't find \(id) in \(name)")
            return
        }
        do {
            try result.source.write(toFile: path, atomically: true, encoding: .utf8)
        } catch {
            AppModel.shared.session.showToast("Couldn't save \(name)")
            return
        }
        if action != "undo" {
            structureEdits.append((path, source, result.source))
            if structureEdits.count > 100 { structureEdits.removeFirst() }
        }
        reloadFrame(path, inPlace: true, own: true)
        let select = result.id.map(jsonString) ?? "null"
        webView.evaluateJavaScript("window.structureEdited(\(jsonString(path)), \(select), \(action == "undo"))")
    }

    /// The markup of a new box, text or image, with `{id}` for its data-id. An image is a
    /// file the user picks; one outside the board's folder is copied into its assets/.
    private func newElement(_ kind: String, for path: String) -> (html: String, base: String)? {
        switch kind {
        case "box":
            return ("<div data-id=\"{id}\" style=\"display: flex; flex-direction: column; gap: var(--space-4); padding: var(--space-6); min-height: var(--space-16); border-radius: var(--radius-md); background: var(--color-surface)\"></div>", "box")
        case "text":
            return ("<p data-id=\"{id}\" style=\"margin: 0; font-size: var(--text-base); color: var(--color-text)\">Text</p>", "text")
        case "image":
            guard let folderURL, let image = pickImage(into: folderURL) else { return nil }
            let src = Self.link(to: image.path, from: (path as NSString).deletingLastPathComponent)
            return ("<img data-id=\"{id}\" src=\"\(src)\" alt=\"\" style=\"display: block; max-width: 100%; height: auto\">", "image")
        default:
            return nil
        }
    }

    private func pickImage(into folder: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = FolderScanner.imageExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.directoryURL = folder.appendingPathComponent("assets")
        panel.message = "Choose an image to insert"
        guard panel.runModal() == .OK, let url = panel.url?.standardizedFileURL else { return nil }
        if url.path.hasPrefix(folder.standardizedFileURL.path + "/") { return url }
        return copyIntoAssets(url, folder.appendingPathComponent("assets"))
    }

    /// Reloads one frame from disk, whatever its recorded date. `inPlace` sends an .html
    /// frame its new text to take without loading; else it starts over. `own`: the change
    /// is likeit's, so the page keeps its undo.
    private func reloadFrame(_ path: String, inPlace: Bool = false, own: Bool = false) {
        let date = contentDate(path)
        fileDates[path] = date
        var file = fileInfo(path, date, html: inPlace)
        if own { file["own"] = true }
        let info = String(data: try! JSONSerialization.data(withJSONObject: file), encoding: .utf8)!
        webView.evaluateJavaScript("window.reloadFile(\(jsonString(path)), \(info))")
    }

    /// Writes .design/selection.json next to the board: the element selected in a
    /// frame, or null. Written only when the selection or its source changes.
    private func writeSelection(_ body: [String: Any]) {
        guard let folderURL, let board = document.url?.lastPathComponent else { return }
        var info: [String: Any] = ["selection": NSNull()]
        if let path = body["path"] as? String, referencedFiles().contains(path),
           let selection = body["selection"] as? [String: Any], let id = selection["id"] as? String {
            let source = (try? String(contentsOfFile: path, encoding: .utf8))
                .flatMap { HTMLSourcePatch.openingTagSource(in: $0, id: id) } ?? ""
            info = [
                "board": board,
                "file": Self.relative(path, to: folderURL),
                "id": id,
                "tag": selection["tag"] as? String ?? "",
                "ancestors": selection["ancestors"] as? [String] ?? [],
                "source": source,
            ]
            if selection["isTextLeaf"] as? Bool == true {
                info["text"] = selection["text"] as? String ?? ""
            }
            if let edges = body["edges"] as? [[String: Any]], !edges.isEmpty {
                info["edges"] = edges
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: info, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8), json != lastSelection else { return }
        lastSelection = json
        info["updated"] = ISO8601DateFormatter().string(from: Date())
        let dir = folderURL.appendingPathComponent(".design", isDirectory: true)
        guard let written = try? JSONSerialization.data(withJSONObject: info, options: [.sortedKeys, .prettyPrinted]) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? written.write(to: dir.appendingPathComponent("selection.json"), options: .atomic)
    }

    // MARK: - Annotations

    private var annotations: AnnotationsFile? {
        guard let folderURL else { return nil }
        let url = folderURL.appendingPathComponent(".design/annotations.json")
        if annotationsFile?.url != url { annotationsFile = AnnotationsFile(folder: folderURL) }
        return annotationsFile
    }

    /// The board's annotations; the file records its date, so only later changes count as news.
    private func readAnnotations() -> [[String: Any]] {
        (annotations?.read() ?? []).filter { $0["frame"] != nil }
    }

    /// Open notes on markdown files in the same annotations.json, for the panel's Copy all.
    private func sendOtherNotes() {
        let others = PreviewNotes.others(in: annotations?.read() ?? [], shown: { $0["frame"] != nil })
        let json = String(data: try! JSONSerialization.data(withJSONObject: others), encoding: .utf8)!
        webView.evaluateJavaScript("window.setOtherNotes?.(\(json))")
    }

    private func sendAnnotations() {
        let list = String(data: try! JSONSerialization.data(withJSONObject: readAnnotations()), encoding: .utf8)!
        webView.evaluateJavaScript("window.setAnnotations(\(list))")
        sendOtherNotes()
    }

    /// One change from the page (add, edit, resolve, reopen, delete) on a fresh read of the
    /// file, so the agent's changes stay; the page then gets the file's list. Pins on a live
    /// frame get the page file behind their route, so the agent knows where to look.
    private func applyAnnotation(_ body: [String: Any]) {
        guard let annotations, let folderURL else { return }
        do {
            try annotations.apply(body) { input in
                guard let frame = input["frame"] as? String, let element = input["element"] as? [String: Any] else { return nil }
                var entry: [String: Any] = ["frame": frame, "element": element]
                if let route = input["route"] as? String { entry["route"] = route }
                if !frame.hasPrefix("http") {
                    entry["file"] = frame
                } else if let file = Self.pageFile(for: frame, from: folderURL) {
                    entry["file"] = file
                }
                return entry
            }
        } catch {
            AppModel.shared.session.showToast(error.message)
        }
        // Also after a failure: the page drops what it showed ahead of the file.
        sendAnnotations()
    }

    /// The board shows a dev server's pages: worth asking the browsers where the user is.
    private var hasLiveFrames: Bool {
        let text = document.text
        let answer = liveFrames.flatMap { $0.text == text ? $0.answer : nil }
            ?? (text.firstMatch(of: #/"https?://(localhost|127\.0\.0\.1):/#) != nil)
        // Also on a hit: an equal text in new storage would make every later comparison slow.
        liveFrames = (text, answer)
        return answer
    }

    /// The last answer and the text it was for: searching a whole board every second adds up.
    private var liveFrames: (text: String, answer: Bool)?

    /// How to start the dev server behind the live frames, for the page's "No dev server"
    /// banner: the nearest package.json from the board's folder up (a board can sit in the
    /// project's likeit/ folder), and the package manager of the nearest lockfile from there
    /// up (in a monorepo it's at the workspace's root).
    private func devServer(from boardFolder: URL) -> [String: Any]? {
        let fm = FileManager.default
        let has = { (folder: URL, name: String) in fm.fileExists(atPath: folder.appendingPathComponent(name).path) }
        guard let folder = Self.upFrom(boardFolder).first(where: { has($0, "package.json") }) else { return nil }
        let lockfiles = [("pnpm-lock.yaml", "pnpm dev"), ("bun.lock", "bun dev"), ("bun.lockb", "bun dev"), ("yarn.lock", "yarn dev"), ("package-lock.json", "npm run dev")]
        // first(where:), as .first would make compactMap eager and look through every folder.
        let command = Self.upFrom(folder).lazy.compactMap { dir in lockfiles.first { has(dir, $0.0) }?.1 }.first { _ in true } ?? "npm run dev"
        let quoted = "'" + folder.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return ["command": command, "folder": folder.lastPathComponent, "copy": "cd \(quoted) && \(command)"]
    }

    /// The folder and its parents, short of the home folder.
    static func upFrom(_ start: URL) -> some Sequence<URL> {
        sequence(first: start) { folder in
            // Stop at "/" by name: a URL from NSURL (open panel, Finder) goes on to "/..", "/../.." and so on.
            let parent = folder.deletingLastPathComponent()
            return folder.path == "/" || parent.path == NSHomeDirectory() ? nil : parent
        }
    }

    /// The page file behind a dev server URL, from the board's folder. The Next.js project
    /// is that folder or one above it (a board can sit in the project's likeit/ folder).
    static func pageFile(for url: String, from boardFolder: URL) -> String? {
        for (depth, folder) in upFrom(boardFolder).enumerated() {
            if let project = NextProject(folder) {
                return project.file(for: url).map { String(repeating: "../", count: depth) + $0 }
            }
        }
        return nil
    }

    private static func isLocalhost(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme ?? "") && ["localhost", "127.0.0.1"].contains(url.host ?? "")
    }

    private static func relative(_ path: String, to folder: URL) -> String {
        let prefix = folder.path + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
    }

    /// A relative, percent-encoded link from the folder `from` to the file `path`, e.g. ../assets/a.png.
    private static func link(to path: String, from folder: String) -> String {
        let to = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        let base = URL(fileURLWithPath: folder).standardizedFileURL.pathComponents
        let shared = zip(to, base).prefix { $0 == $1 }.count
        let parts = Array(repeating: "..", count: base.count - shared) + to[shared...]
        return parts.map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }.joined(separator: "/")
    }

    private static func isHTML(_ path: String) -> Bool {
        FolderScanner.htmlExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    /// DESIGN.md, MOTION.md, motion.js and AGENTS.md, whatever their case, for the panel's Design,
    /// Motion and Agents tabs: next to the board, else in the likeit/ folder beside it (a board from
    /// a Next.js project sits at the project's root). The stamp changes when one is added, removed or saved.
    private func docsFiles() -> (urls: [String: URL], stamp: String) {
        guard let folderURL else { return ([:], "") }
        let folders = [folderURL, folderURL.appendingPathComponent("likeit")]
        let listings = folders.map { (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? [] }
        var urls: [String: URL] = [:]
        var stamp = ""
        for (key, file) in [("design", "design.md"), ("motion", "motion.md"), ("motionJS", "motion.js"), ("agents", "agents.md")] {
            guard let url = zip(folders, listings).lazy.compactMap({ folder, names in
                names.first(where: { $0.lowercased() == file }).map { folder.appendingPathComponent($0) }
            }).first else { continue }
            urls[key] = url
            stamp += "\(url.path)\(OpenDocument.modificationDate(url)?.timeIntervalSince1970 ?? 0)|"
        }
        return (urls, stamp)
    }

    private func docs() -> [String: Any] {
        let (urls, stamp) = docsFiles()
        docsStamp = stamp
        return urls.mapValues { ["path": $0.path, "text": (try? String(contentsOf: $0, encoding: .utf8)) ?? ""] }
    }

    /// The project's tokens.css, next to the canvas file.
    private func tokensModificationDate() -> Date? {
        guard let folderURL else { return nil }
        return OpenDocument.modificationDate(folderURL.appendingPathComponent("tokens.css"))
    }

    private func tokensCSS() -> String {
        guard let folderURL,
              let css = try? String(contentsOf: folderURL.appendingPathComponent("tokens.css"), encoding: .utf8) else { return "" }
        return css
    }

    /// The custom properties of the first `:root` block, in source order, as
    /// [{name, value}] with the names as written ("--space-4"). Frames are sandboxed
    /// and can't read tokens.css, so the page gets them from here.
    static func tokens(in css: String) -> [[String: String]] {
        let stripped = css.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
        let root = try! NSRegularExpression(pattern: #":root\s*\{([^}]*)\}"#)
        guard let match = root.firstMatch(in: stripped, range: NSRange(stripped.startIndex..., in: stripped)),
              let range = Range(match.range(at: 1), in: stripped) else { return [] }
        return stripped[range].split(separator: ";").compactMap { declaration in
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.hasPrefix("--") else { return nil }
            return ["name": name, "value": parts[1].trimmingCharacters(in: .whitespacesAndNewlines)]
        }
    }

    /// `text` with the index-th task box (`- [ ]`, `* [x]`, `1. [ ]`, also in
    /// quotes) set, counting like marked: boxes in fenced code don't count.
    static func settingTask(_ index: Int, checked: Bool, in text: String) -> String? {
        let task = try! NSRegularExpression(pattern: #"^((?:>\s?)*\s*(?:[-*+]|\d+[.)])\s+)\[[ xX]\](?=\s|$)"#)
        var lines = text.components(separatedBy: "\n")
        var fence: String?
        var count = 0
        for (i, line) in lines.enumerated() {
            let trimmed = line.drop { $0 == " " }
            if let marker = fence {
                if trimmed.hasPrefix(marker) { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(3))
                continue
            }
            let range = NSRange(line.startIndex..., in: line)
            guard let match = task.firstMatch(in: line, range: range) else { continue }
            if count == index {
                let prefix = (line as NSString).substring(with: match.range(at: 1))
                let rest = (line as NSString).substring(from: match.range.upperBound)
                lines[i] = prefix + (checked ? "[x]" : "[ ]") + rest
                return lines.joined(separator: "\n")
            }
            count += 1
        }
        return nil
    }

    /// Documents the app shows open in a tab; anything else (images) in its own app.
    private func openFile(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        let shown = FolderScanner.markdownExtensions.union(FolderScanner.htmlExtensions)
            .union(FolderScanner.canvasExtensions).union(FolderScanner.codeExtensions)
        if shown.contains(ext) {
            AppModel.shared.session.select(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// "path › node "id" (file)" for the selected node, for pasting to an agent.
    private func copyReference() {
        webView.evaluateJavaScript("window.selectedNode?.()") { [weak self] result, _ in
            guard let self, let url = document.url else { return }
            guard let node = result as? [String: Any], let id = node["id"] as? String else {
                AppModel.shared.session.showToast("Select a node first")
                return
            }
            var reference = "\(url.path) › node \"\(id)\""
            if let file = node["file"] as? String { reference += " (\(file))" }
            if let text = node["text"] as? String, !text.isEmpty {
                reference += "\n" + text.split(separator: "\n").map { "> \($0)" }.joined(separator: "\n")
            }
            AppModel.shared.copy(reference, toast: "Reference copied")
        }
    }

    // MARK: - Dropping files

    private static let droppable = ["html", "htm", "md", "png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "heic"]

    /// Files dragged in from Finder are copied to assets/ next to the canvas (so
    /// the folder stays self-contained) and become nodes at the drop point.
    private func drop(_ files: [URL], at point: CGPoint) -> Bool {
        guard let folderURL else { return false }
        let assets = folderURL.appendingPathComponent("assets")
        var added: [[String: Any]] = []
        for source in files where Self.droppable.contains(source.pathExtension.lowercased()) {
            guard let target = copyIntoAssets(source, assets) else { continue }
            var node: [String: Any] = ["file": "assets/" + target.lastPathComponent]
            if let size = NSImage(contentsOf: target)?.size, size.width > 0, size.height > 0 {
                node["width"] = size.width
                node["height"] = size.height
            }
            added.append(node)
        }
        guard !added.isEmpty else { return false }
        let json = String(data: try! JSONSerialization.data(withJSONObject: added), encoding: .utf8)!
        webView.evaluateJavaScript("window.addFiles(\(json), \(point.x), \(point.y))")
        return true
    }

    /// Copies `source` into `assets`, with "-2", "-3"… on a name clash. A file
    /// already in assets/ is used as it is.
    private func copyIntoAssets(_ source: URL, _ assets: URL) -> URL? {
        let fm = FileManager.default
        if source.deletingLastPathComponent().standardizedFileURL == assets.standardizedFileURL { return source }
        do {
            try fm.createDirectory(at: assets, withIntermediateDirectories: true)
            let base = source.deletingPathExtension().lastPathComponent
            let ext = source.pathExtension
            var target = assets.appendingPathComponent(source.lastPathComponent)
            var n = 2
            while fm.fileExists(atPath: target.path) {
                target = assets.appendingPathComponent("\(base)-\(n)").appendingPathExtension(ext)
                n += 1
            }
            try fm.copyItem(at: source, to: target)
            return target
        } catch {
            AppModel.shared.session.showToast("Couldn't copy \(source.lastPathComponent)")
            return nil
        }
    }

    // MARK: - Navigation

    // The board's own page never navigates, whatever asks (a link, a form, a script): its main
    // frame holds only what load() put there, so only that page reaches Swift. A link inside a
    // frame may move that frame to another local screen (a clickable prototype), and a dev
    // server's page (a live frame) may move to another of its pages; web links open in the browser.
    // (Keep the handler @MainActor like WebKit's, or under Swift 6 this silently
    // stops matching the protocol.)
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let isMain = navigationAction.targetFrame?.isMainFrame ?? true
        let type = navigationAction.navigationType
        let target = navigationAction.request.url
        if isMain, type == .other, target != nil, target == ownLoad {
            ownLoad = nil
            return decisionHandler(.allow)
        }
        // A frame's own loads, forms and scripts.
        if !isMain, type != .linkActivated { return decisionHandler(.allow) }
        if !isMain, let target, target.scheme == "mdfile" || Self.isLocalhost(target) {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)
        // Reload (the context menu): the board is loaded again from here.
        if isMain, type == .reload { return load() }
        if type == .linkActivated, let target, ["http", "https", "mailto"].contains(target.scheme ?? "") {
            NSWorkspace.shared.open(target)
        }
    }
}

/// The board page's "is the dev server there?" (canvas.js). Frames can't ask.
private final class ServerProbe: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard message.frameInfo.isMainFrame, let address = message.body as? String else { return (false, nil) }
        return (await CanvasController.isListening(at: address), nil)
    }
}
