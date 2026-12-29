import AppKit
import CryptoKit
import WebKit

/// What the editor pool hosts per document.
@MainActor
protocol DocumentViewController: AnyObject {
    var webView: EditorWebView { get }
    var isReady: Bool { get }
    var onReady: (() -> Void)? { get set }
}

extension EditorController: DocumentViewController {}

/// Renders an .html file read-only, with the theme runtime and Chart.js
/// injected and all network access blocked. Reloads when the file changes on
/// disk (the session's disk check), so an agent writing the file can be followed live.
/// Loads through mdfile:// like the canvas's frames, so files beside the page's own
/// folder (../tokens.css, ../assets/) load too, and links between pages work.
@MainActor
final class HTMLViewerController: NSObject, DocumentViewController, WKNavigationDelegate, WKScriptMessageHandler {
    let webView: EditorWebView
    private let url: URL
    /// The page on screen, which a link may have led to, and its notes.
    private var page: URL
    private var notes: PreviewNotes
    private let messageProxy = WeakMessageHandler()
    private(set) var isReady = false
    var onReady: (() -> Void)?
    /// What isn't saved yet, by the page it's on: the note being written ("draft") and the
    /// edit of a saved one ("editDraft"). preview-comments.js sends each as it changes and
    /// gets them back after a reload. Gone with the tab.
    private var drafts: [String: [String: [String: Any]]] = [:]

    /// Nothing loads until the offline rules are installed.
    private var isOffline = false

    init(document: OpenDocument, url: URL) {
        self.url = url
        page = url
        notes = PreviewNotes(file: url)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalFileSchemeHandler(), forURLScheme: "mdfile")
        config.userContentController.add(messageProxy, contentWorld: PreviewNotes.world, name: "previewNotes")
        webView = EditorWebView(frame: .zero, configuration: config)
        super.init()
        messageProxy.target = self
        webView.navigationDelegate = self
        webView.fileURL = { [url] in url }
        document.onReload = { [weak self] in self?.reload() }
        document.onDiskCheck = { [weak self] in
            guard let self, notes.changedOnDisk() else { return }
            sendNotes()
        }

        PreviewRuntime.blockNetwork(webView.configuration.userContentController) { [weak self] installed in
            guard let self else { return }
            isOffline = installed
            if installed {
                reload()
            } else {
                // Fail closed: without the rules the page could reach the network.
                webView.loadHTMLString(
                    "<meta name=color-scheme content='light dark'><p style='font: 16px system-ui; padding: 32px'>This file can't be shown because network blocking couldn't be turned on.</p>",
                    baseURL: nil
                )
            }
        }
    }

    private func reload() {
        guard isOffline else { return }
        installScripts()
        var components = URLComponents()
        components.scheme = "mdfile"
        components.host = ""
        components.path = url.path
        webView.load(URLRequest(url: components.url!))
    }

    /// The notes' script names the page it's for, so another page needs it installed anew.
    private func turnNotes(to file: URL) {
        guard file.path != page.path else { return }
        page = file
        notes = PreviewNotes(file: file)
        installScripts()
    }

    private func installScripts() {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(WKUserScript(
            source: PreviewRuntime.script(),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        controller.addUserScript(WKUserScript(
            source: notes.script(theme: ThemeSettings.shared.cssVariables),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true,
            in: PreviewNotes.world
        ))
    }

    /// Messages from preview-comments.js (built from editor/src/page-notes.js), which runs in its own content world.
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "previewNotes", let body = message.body as? [String: Any] else { return }
        if body["action"] as? String == "reload" {
            // The page on screen, which may be one a link led to; files load fresh (no-store).
            webView.reload()
            return
        }
        if PreviewNotes.handleCopy(body, folder: notes.folder) { return }
        if body["action"] as? String == "openLink" {
            // A link in the agent's reply: the browser, as on the board.
            if let href = body["href"] as? String, let target = URL(string: href), target.scheme != nil { NSWorkspace.shared.open(target) }
            return
        }
        // Named by the sender: the old page's last message can arrive once the next is loading.
        let page = body["page"] as? String ?? ""
        if let kind = body["action"] as? String, kind == "draft" || kind == "editDraft" {
            drafts[page, default: [:]][kind] = body["draft"] as? [String: Any]
            return
        }
        if body["action"] as? String != "ready" { notes.apply(body) }
        sendNotes()
        if body["action"] as? String == "ready", let kept = drafts[page] { restore(kept) }
    }

    private func restore(_ kept: [String: [String: Any]]) {
        var kept = kept
        // Focusing a box would take the keyboard from whatever else in the window has it.
        if webView.window?.firstResponder !== webView {
            for kind in kept.keys { kept[kind]?["focused"] = false }
        }
        let json = String(data: try! JSONSerialization.data(withJSONObject: kept), encoding: .utf8)!
        webView.evaluateJavaScript("window.likeitNotes?.restore(\(json))", in: nil, in: PreviewNotes.world) { _ in }
    }

    private func sendNotes() {
        let json = String(data: try! JSONSerialization.data(withJSONObject: notes.read()), encoding: .utf8)!
        webView.evaluateJavaScript("window.likeitNotes?.set(\(json))", in: nil, in: PreviewNotes.world) { _ in }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        reload()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !isReady else { return }
        isReady = true
        onReady?()
        onReady = nil
    }

    // Links to local files (anchors, the next page) open in place, like a browser;
    // anything else opens outside the app. A change on disk brings back the tab's own file.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if navigationAction.navigationType == .linkActivated, let target = navigationAction.request.url,
           target.scheme != "mdfile" {
            decisionHandler(.cancel)
            NSWorkspace.shared.open(target)
        } else {
            if navigationAction.targetFrame?.isMainFrame == true, let target = navigationAction.request.url, target.scheme == "mdfile" {
                turnNotes(to: URL(fileURLWithPath: target.path))
            }
            decisionHandler(.allow)
        }
    }

    // A link to a missing page leaves the old one on screen.
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if let shown = webView.url, shown.scheme == "mdfile" { turnNotes(to: URL(fileURLWithPath: shown.path)) }
    }
}

/// Comments on a page in its own tab: the same .design/annotations.json as the board
/// that shows the page, so a note left here shows on the board and reaches the agent.
/// Without a board, the notes go beside the page.
@MainActor
final class PreviewNotes {
    static let world = WKContentWorld.world(name: "likeit-comments")
    private static let source = try! String(contentsOf: Bundle.module.url(forResource: "Web", withExtension: nil)!
        .appendingPathComponent("preview-comments.js"), encoding: .utf8)

    /// The board's folder, and the page's path from it, as the board's frames name it.
    let folder: URL
    let frame: String
    private let file: AnnotationsFile

    /// `anyBoard`: a markdown file isn't always on a board, so the nearest folder with
    /// any board will do, and its notes show beside the board's.
    init(file: URL, anyBoard: Bool = false) {
        let file = file.standardizedFileURL
        folder = (Self.board(showing: file) ?? (anyBoard ? Self.board(showing: file, any: true) : nil))?
            .deletingLastPathComponent() ?? file.deletingLastPathComponent()
        frame = String(file.path.dropFirst(folder.path.count + 1))
        self.file = AnnotationsFile(folder: folder)
    }

    /// The nearest .canvas up to three levels above the page that shows it, or any .canvas.
    static func board(showing file: URL, any: Bool = false) -> URL? {
        let file = file.standardizedFileURL
        var dir = file.deletingLastPathComponent()
        for _ in 0..<4 {
            let boards = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "canvas" }
            if any, let board = boards.first { return board }
            for board in boards {
                guard let data = try? Data(contentsOf: board),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let nodes = json["nodes"] as? [[String: Any]] else { continue }
                let shows = nodes.contains { node in
                    guard node["type"] as? String == "file", let path = node["file"] as? String else { return false }
                    let target = path.hasPrefix("/") ? URL(fileURLWithPath: path) : dir.appendingPathComponent(path)
                    return target.standardizedFileURL.path == file.path
                }
                if shows { return board }
            }
            let up = dir.deletingLastPathComponent()
            if up.path == dir.path { break }
            dir = up
        }
        return nil
    }

    // MARK: Copy all

    /// The panel's Copy and Copy all; false for any other message. An untitled file has no
    /// folder to copy all from.
    static func handleCopy(_ body: [String: Any], folder: URL?) -> Bool {
        switch body["action"] as? String {
        case "copy":
            if let text = body["text"] as? String {
                AppModel.shared.copy(AgentModels.shared.appendModelLine(to: text), toast: body["toast"] as? String ?? "Copied for your agent")
            }
        case "copyAll":
            if let folder { copyAll(folder: folder) }
        default:
            return false
        }
        return true
    }

    /// What Copy all adds to a panel: the open notes in the file it doesn't show, and
    /// which files they're on. Sent as `others` ({count, files, maxN}).
    static func others(in entries: [[String: Any]], shown: ([String: Any]) -> Bool) -> [String: Any] {
        let open = entries.filter { AnnotationsFile.isOpen($0) && !shown($0) }
        let files = open.compactMap { ($0["file"] ?? $0["frame"]) as? String }
        // The highest number in the file, so the board's new pin shows the number it'll get.
        let maxN = entries.compactMap { $0["n"] as? Int }.max() ?? 0
        return ["count": open.count, "files": Array(NSOrderedSet(array: files)) as? [String] ?? files, "maxN": maxN]
    }

    /// Copy all: every open note in the folder's annotations.json in one prompt, from a
    /// fresh read, by file; markdown notes by their passage, the rest by frame and element.
    static func copyAll(folder: URL) {
        let file = AnnotationsFile(folder: folder)
        guard let prompt = allPrompt(file.read(), file: file.url) else { return }
        AppModel.shared.copy(AgentModels.shared.appendModelLine(to: prompt.text),
                             toast: "\(prompt.count) annotation\(prompt.count == 1 ? "" : "s") copied for your agent")
    }

    /// Copy all's prompt for the open entries of `file`, and how many it holds; nil when none are open.
    static func allPrompt(_ entries: [[String: Any]], file url: URL) -> (text: String, count: Int)? {
        let open = entries.filter(AnnotationsFile.isOpen)
        guard !open.isEmpty else { return nil }
        let fileOf = { (entry: [String: Any]) in (entry["file"] ?? entry["frame"]) as? String ?? "" }
        let n = { (entry: [String: Any]) in entry["n"] as? Int ?? 0 }
        let sorted = open.sorted { (fileOf($0), n($0)) < (fileOf($1), n($1)) }
        let short = { (text: String, max: Int) in text.count > max ? String(text.prefix(max - 1)) + "…" : text }
        let lines = sorted.map { entry -> String in
            let note = entry["note"] as? String ?? ""
            if let anchor = entry["anchor"] as? [String: Any] {
                let where_ = (anchor["line"] as? Int).map { "\(fileOf(entry)):\($0)" } ?? fileOf(entry)
                return "\(n(entry)). \(where_) · \"\(short(anchor["quote"] as? String ?? "", 120))\"\n   \(note)"
            }
            let element = entry["element"] as? [String: Any] ?? [:]
            var parts = [(entry["route"] ?? entry["frame"]) as? String ?? ""]
            if let file = entry["file"] as? String, file != entry["frame"] as? String { parts.append(file) }
            if let id = element["dataId"] as? String { parts.append("[data-id=\"\(id)\"]") }
            if let components = element["components"] as? [String], !components.isEmpty { parts.append(components.joined(separator: " › ")) }
            if let text = element["text"] as? String, !text.isEmpty { parts.append("\"\(short(text, 80))\"") }
            return "\(n(entry)). \(parts.joined(separator: " · "))\n   \(note)"
        }
        let ids = sorted.compactMap { $0["id"] as? String }.joined(separator: ", ")
        let text = "Handle these annotations from \(url.path) (id: \(ids)). " +
            "A note on a page or a board frame names the frame, its file and the element (data-id, React components, text). " +
            "A note on a .md file quotes its passage: \"anchor.quote\" as the editor shows it (markdown marks stripped), " +
            "with \"anchor.line\" as a best guess. An annotation is a question or a change: answer it or make the change in its file. " +
            "When one is done, set its \"status\" to \"resolved\", \"resolvedBy\" to \"agent\" and add a short \"reply\" " +
            "with your answer or what you changed.\n\n" + lines.joined(separator: "\n")
        return (text, sorted.count)
    }

    /// The panel's accent and fonts come from Brand, as everywhere in the app.
    func script(theme: [String: String]) -> String {
        let config: [String: Any] = ["frame": frame, "folder": folder.path, "theme": theme]
        let json = String(data: try! JSONSerialization.data(withJSONObject: config), encoding: .utf8)!
        return "window.__likeitNotes = \(json);\n\(Self.source)"
    }

    /// True once per change to the file, by the agent or the board.
    func changedOnDisk() -> Bool {
        file.changedOnDisk()
    }

    /// Every note in the file; the page shows its own.
    func read() -> [[String: Any]] {
        file.read()
    }

    /// add, edit, resolve, reopen or delete, on a fresh read so the board's and the agent's
    /// changes stay, with a toast when it can't. A new note's fields come from here, not the
    /// page: it only sends the element and note.
    func apply(_ body: [String: Any]) {
        do {
            try file.apply(body) { [frame] input in
                // A page's note sits on an element of a frame; a markdown note on a passage
                // of text, with no frame, so boards and pages leave it alone.
                if let element = input["element"] as? [String: Any] {
                    return ["file": frame, "frame": frame, "element": element]
                }
                if let anchor = input["anchor"] as? [String: Any], anchor["quote"] is String {
                    return ["file": frame, "anchor": anchor]
                }
                return nil
            }
        } catch {
            AppModel.shared.session.showToast(error.message)
        }
    }
}

/// The theme runtime + Chart.js bundle shared with ```html previews.
@MainActor
enum PreviewRuntime {
    private static let webDir = Bundle.module.url(forResource: "Web", withExtension: nil)!
    private static let chart = try! String(contentsOf: webDir.appendingPathComponent("vendor/chart.lazy.js"), encoding: .utf8)
    private static let runtime = try! String(contentsOf: webDir.appendingPathComponent("preview-runtime.js"), encoding: .utf8)
    /// Changes when a build changes what pages are drawn with: kept pictures of them are old then.
    static let version = SHA256.hash(data: Data((chart + runtime + fontFaces).utf8))
        .prefix(8).map { String(format: "%02x", $0) }.joined()

    /// Geist and Geist Mono as @font-face rules with data: URLs. Pages here have no file
    /// origin (sandboxed frames allow only data: fonts), so they can't load Fonts/ by URL.
    private static let fontFaces: String = {
        guard let dir = Bundle.module.url(forResource: "Fonts", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return "" }
        return files.sorted { $0.path < $1.path }.compactMap { file -> String? in
            // geist-mono-latin-500-normal.woff2 -> 'Geist Mono', weight 500
            let name = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "woff2", let range = name.range(of: "-latin-"),
                  let data = try? Data(contentsOf: file) else { return nil }
            let family = name.hasPrefix("geist-mono") ? Brand.monoFont : Brand.font
            let weight = name[range.upperBound...].prefix { $0 != "-" }
            return "@font-face{font-family:'\(family)';font-weight:\(weight);font-display:block;" +
                "src:url(data:font/woff2;base64,\(data.base64EncodedString())) format('woff2')}"
        }.joined()
    }()

    /// `canvas`: the board's web view. Its appearance is the frames' theme, so the
    /// canvas page gets the app's theme as `appTheme` instead.
    static func script(canvas: Bool = false) -> String {
        let vars = ThemeSettings.shared.cssVariables
        let theme: [String: Any] = [
            "primary": vars["--color-primary"] ?? "",
            "fontBody": vars["--font-body"] ?? "",
            "fontMono": vars["--font-mono"] ?? "",
            "fontFaces": fontFaces,
            "canvas": canvas,
            "appTheme": appTheme,
        ]
        let json = String(data: try! JSONSerialization.data(withJSONObject: theme), encoding: .utf8)!
        return "window.__mdTheme = \(json);\n\(chart)\n\(runtime)"
    }

    /// "dark" or "light": the app's effective appearance.
    static var appTheme: String {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? "dark" : "light"
    }

    private static var networkRules: [Bool: WKContentRuleList] = [:]

    /// Blocks every http(s)/ws request: rendered HTML stays offline, like the editor.
    /// With `allowLocalhost` (the canvas), a dev server on localhost still gets through,
    /// so a board can show a running Next.js app with hot reload.
    /// Calls `done(false)` if the rules couldn't be compiled.
    static func blockNetwork(_ controller: WKUserContentController, allowLocalhost: Bool = false,
                             then done: @escaping (Bool) -> Void) {
        if let list = networkRules[allowLocalhost] {
            controller.add(list)
            return done(true)
        }
        // One rule per scheme and host: content blockers don't support | in url-filter.
        var rules = [#"{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}"#,
                     #"{"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}}"#]
        if allowLocalhost {
            for filter in [#"^https?://localhost:"#, #"^https?://127\\.0\\.0\\.1:"#,
                           #"^wss?://localhost:"#, #"^wss?://127\\.0\\.0\\.1:"#] {
                rules.append(#"{"trigger":{"url-filter":"\#(filter)"},"action":{"type":"ignore-previous-rules"}}"#)
            }
            // The canvas page can be on the server's own host: an .html frame still sends it no cookies.
            for scheme in ["^https?://", "^wss?://"] {
                rules.append(#"{"trigger":{"url-filter":"\#(scheme)","if-frame-url":["^mdfile:"]},"action":{"type":"block-cookies"}}"#)
            }
        }
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: allowLocalhost ? "md-offline-localhost" : "md-offline",
            encodedContentRuleList: "[\(rules.joined(separator: ","))]"
        ) { list, _ in
            MainActor.assumeIsolated {
                if let list {
                    networkRules[allowLocalhost] = list
                    controller.add(list)
                }
                done(list != nil)
            }
        }
    }
}
