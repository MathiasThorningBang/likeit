import AppKit
import Combine
import UniformTypeIdentifiers
import WebKit

/// Owns one WKWebView running the Crepe editor for exactly one document.
/// Pooled per workspace so switching files never touches editor content
/// (each file keeps its own ProseMirror undo history).
@MainActor
final class EditorController: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let webView: EditorWebView
    private let document: OpenDocument
    private let messageProxy = WeakMessageHandler()
    private var subscriptions: Set<AnyCancellable> = []
    /// Comments on passages of this file, in the nearest board's .design/annotations.json.
    private var notes: PreviewNotes?

    /// True once Crepe has rendered the document. The host keeps the web view
    /// hidden until then, so switching files never shows a blank editor.
    private(set) var isReady = false
    var onReady: (() -> Void)?

    /// Relative images and links resolve against the document's own folder —
    /// projects can live anywhere on disk.
    private var folderURL: URL? { document.url?.deletingLastPathComponent() }

    init(document: OpenDocument) {
        self.document = document

        // Handlers must be registered before WKWebView(configuration:) — the
        // web view copies its configuration. The weak proxy breaks the retain
        // cycle userContentController would otherwise create.
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalFileSchemeHandler(), forURLScheme: "mdfile")
        config.userContentController.add(messageProxy, name: "contentChanged")
        config.userContentController.add(messageProxy, name: "openLink")
        config.userContentController.add(messageProxy, name: "editorReady")
        config.userContentController.add(messageProxy, name: "comments")
        webView = EditorWebView(frame: .zero, configuration: config)

        super.init()
        messageProxy.target = self
        webView.navigationDelegate = self
        webView.fileURL = { [document] in document.url }
        webView.copyReference = { [document] selection in document.copyReference(to: selection) }
        webView.comment = { [weak self] in self?.webView.evaluateJavaScript("window.commentOnSelection?.()") }
        notes = document.url.map { PreviewNotes(file: $0, anyBoard: true) }
        // "Save As" moves the document: point relative paths at the new folder.
        document.$url
            .dropFirst()
            .sink { [weak self] url in
                self?.applyBase(url)
                self?.notes = url.map { PreviewNotes(file: $0, anyBoard: true) }
                self?.sendComments()
            }
            .store(in: &subscriptions)
        document.onReload = { [weak self] in self?.showDiskVersion() }
        // Words and tokens for the Contents tab. $text publishes the new text before it's set.
        document.$text
            .dropFirst()
            .sink { [weak self] text in self?.sendStats(text) }
            .store(in: &subscriptions)
        // The agent resolving or answering a comment shows within a second.
        document.onDiskCheck = { [weak self] in
            guard let self, let notes, notes.changedOnDisk() else { return }
            sendComments()
        }

        let webDir = Bundle.module.url(forResource: "Web", withExtension: nil)!
        webView.loadFileURL(webDir.appendingPathComponent("editor.html"), allowingReadAccessTo: webDir)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyTheme()
        let baseJSON = folderURL.map { jsonString(baseHref($0)) } ?? "null"
        webView.evaluateJavaScript("window.initEditor(\(jsonString(document.text)), \(baseJSON))")
        sendStats(document.text)
    }

    private func sendStats(_ text: String) {
        webView.evaluateJavaScript("window.setStats?.(\(jsonString(OpenDocument.stats(for: text))))")
    }

    // WebKit killed the page (crash or memory pressure): reload it with the current text.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    /// Percent-encoded: a "#" or "?" in a folder's name would end the path.
    private func baseHref(_ folder: URL) -> String {
        var components = URLComponents()
        components.scheme = "mdfile"
        components.host = ""
        components.path = folder.path + "/"
        return components.string!
    }

    private func applyBase(_ url: URL?) {
        guard let folder = url?.deletingLastPathComponent() else { return }
        webView.evaluateJavaScript("""
            (document.querySelector('base') ?? document.head.appendChild(document.createElement('base')))
                .href = \(jsonString(baseHref(folder)))
            """)
    }

    /// The file changed on disk and the document took the new text.
    private func showDiskVersion() {
        webView.evaluateJavaScript("window.setMarkdown(\(jsonString(document.text)))")
    }

    private func applyTheme() {
        let script = ThemeSettings.shared.cssVariables
            .map { "s.setProperty(\(jsonString($0.key)), \(jsonString($0.value)));" }
            .joined()
        // themeChanged redraws ```html/```mermaid previews with the new tokens.
        webView.evaluateJavaScript(
            "(s => { \(script) })(document.documentElement.style); window.themeChanged?.()"
        )
    }

    // Links must never navigate the editor web view itself; Cmd+clicks are opened
    // externally via the openLink message instead. (Keep the handler @MainActor like
    // WebKit's, or under Swift 6 this silently stops matching the protocol.)
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.navigationType == .linkActivated ? .cancel : .allow)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // ```html previews run in iframes; only the editor page itself may talk to Swift.
        guard message.frameInfo.isMainFrame else { return }
        switch message.name {
        case "contentChanged":
            guard let markdown = message.body as? String else { return }
            document.textChanged(markdown)
        case "openLink":
            guard let target = message.body as? String else { return }
            openLink(target)
        case "editorReady":
            isReady = true
            onReady?()
            onReady = nil
            sendComments()
        case "comments":
            guard let body = message.body as? [String: Any] else { return }
            handleComment(body)
        default:
            break
        }
    }

    // MARK: - Comments

    /// This file's comments and where they live, for the panel and its Copy for agent.
    private func sendComments() {
        guard isReady else { return }
        let all = notes?.read() ?? []
        let shown = { (entry: [String: Any]) in entry["anchor"] != nil && entry["file"] as? String == self.notes?.frame }
        let list = all.filter(shown)
        let config: [String: Any] = ["folder": notes?.folder.path ?? "", "file": notes?.frame ?? "", "saved": notes != nil,
                                     "others": PreviewNotes.others(in: all, shown: shown)]
        guard let listJSON = try? JSONSerialization.data(withJSONObject: list),
              let configJSON = try? JSONSerialization.data(withJSONObject: config) else { return }
        webView.evaluateJavaScript("window.setComments?.(\(String(decoding: listJSON, as: UTF8.self)), \(String(decoding: configJSON, as: UTF8.self)))")
    }

    private func handleComment(_ body: [String: Any]) {
        if body["action"] as? String == "copy" {
            guard let text = body["text"] as? String else { return }
            AppModel.shared.copy(AgentModels.shared.appendModelLine(to: text), toast: body["toast"] as? String ?? "Copied for your agent")
            return
        }
        if body["action"] as? String == "copyAll" {
            if let notes { PreviewNotes.copyAll(folder: notes.folder) }
            return
        }
        guard let notes else {
            AppModel.shared.session.showToast("Save the file to annotate it")
            return
        }
        var body = body
        // The line the passage starts on, from the saved text, as a hint for the agent.
        if var annotation = body["annotation"] as? [String: Any], var anchor = annotation["anchor"] as? [String: Any],
           let quote = anchor["quote"] as? String {
            document.flush()
            if let line = document.line(of: quote, prefix: anchor["prefix"] as? String ?? "",
                                        suffix: anchor["suffix"] as? String ?? "") { anchor["line"] = line }
            annotation["anchor"] = anchor
            body["annotation"] = annotation
        }
        notes.apply(body)
        sendComments()
    }

    private func openLink(_ raw: String) {
        if raw.hasPrefix("#") { return } // in-document anchor, nothing to open
        if let url = URL(string: raw), let scheme = url.scheme {
            if scheme == "file" {
                openLocalPath(url.path)
            } else {
                NSWorkspace.shared.open(url) // http(s) -> browser, mailto -> Mail, etc.
            }
            return
        }
        // A "#" may be part of a path (~/dev/C#/notes.md); else it starts an anchor
        // (notes.md#heading), which isn't.
        if let url = localURL(raw), FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            openLocalPath(raw.split(separator: "#", maxSplits: 1).first.map(String.init) ?? raw)
        }
    }

    private func openLocalPath(_ raw: String) {
        if let url = localURL(raw) { NSWorkspace.shared.open(url) }
    }

    /// Nil for a relative path in an unsaved document: nothing to resolve it against.
    private func localURL(_ raw: String) -> URL? {
        let decoded = raw.removingPercentEncoding ?? raw
        let expanded = (decoded as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded) }
        return folderURL.map { URL(fileURLWithPath: expanded, relativeTo: $0).standardizedFileURL }
    }
}

extension OpenDocument {
    /// Copy as Reference for a text view. Saved first, so the agent that reads the file
    /// finds the same lines.
    func copyReference(to selection: String) {
        guard !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            AppModel.shared.session.showToast("Select some text first")
            return
        }
        flush()
        guard let reference = reference(to: selection) else { return }
        AppModel.shared.copy(reference, toast: "Reference copied")
    }
}

/// A string as a JavaScript string literal, for evaluateJavaScript.
func jsonString(_ string: String) -> String {
    let data = try! JSONSerialization.data(withJSONObject: [string])
    let array = String(data: data, encoding: .utf8)!
    return String(array.dropFirst().dropLast())
}

/// Web view whose context menu starts with "Copy Path" and "Copy as Reference"
/// for saved documents — the quickest way to point an AI agent at the file.
final class EditorWebView: WKWebView {
    var fileURL: () -> URL? = { nil }
    /// "Copy as Reference"; the menu has it only where this is set.
    var copyReference: ((String) -> Void)?
    /// Comment on the selection; set for markdown documents only.
    var comment: (() -> Void)?
    /// Takes over file drops from Finder (the canvas), with the drop point in
    /// page coordinates. Returns false to leave the drop to WebKit.
    var fileDrop: (([URL], CGPoint) -> Bool)?

    private func droppedFiles(_ sender: NSDraggingInfo) -> [URL] {
        guard fileDrop != nil else { return [] }
        return sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    // Without these, WebKit would handle a dropped file by navigating to it.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFiles(sender).isEmpty ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFiles(sender).isEmpty ? super.draggingUpdated(sender) : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = droppedFiles(sender)
        guard let fileDrop, !files.isEmpty else { return super.performDragOperation(sender) }
        let point = convert(sender.draggingLocation, from: nil)
        return fileDrop(files, CGPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y))
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        guard let url = fileURL() else { return }
        let item = NSMenuItem(title: "Copy Path", action: #selector(copyPath(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = url
        // WebKit offers Copy whether or not text is selected, so there's no way
        // to tell here; the selection is read on click.
        var items = [item]
        if copyReference != nil {
            let reference = NSMenuItem(title: "Copy as Reference", action: #selector(copySelectionAsReference(_:)), keyEquivalent: "")
            reference.target = self
            items.append(reference)
        }
        if comment != nil {
            let add = NSMenuItem(title: "Annotate", action: #selector(commentOnSelection(_:)), keyEquivalent: "c")
            add.keyEquivalentModifierMask = [.command, .option]
            add.target = self
            items.append(add)
        }
        for (index, item) in (items + [.separator()]).enumerated() { menu.insertItem(item, at: index) }
    }

    @objc private func commentOnSelection(_ sender: NSMenuItem) {
        comment?()
    }

    @objc private func copyPath(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        AppModel.shared.copyPath(url)
    }

    @objc private func copySelectionAsReference(_ sender: NSMenuItem) {
        evaluateJavaScript("getSelection().toString()") { [weak self] result, _ in
            self?.copyReference?(result as? String ?? "")
        }
    }
}

/// WKUserContentController retains its message handlers; this proxy keeps the
/// EditorController (and thereby the whole web view graph) deallocatable.
final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// Serves local files (images next to the .md document) to the web view via mdfile:///absolute/path.
final class LocalFileSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else { return }
        let fileURL = URL(fileURLWithPath: url.path)
        do {
            let data = try Data(contentsOf: fileURL)
            let mime = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType
                ?? "application/octet-stream"
            // no-store: a reloaded page must see edited CSS/JS next to it, not a cached copy.
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": mime,
                    "Content-Length": String(data.count),
                    "Cache-Control": "no-store",
                ]
            )!
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}
