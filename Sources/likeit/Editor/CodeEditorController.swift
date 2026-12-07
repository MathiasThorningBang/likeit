import AppKit
import Combine
import WebKit

/// A code file (tokens.css, a script, JSON) in a CodeMirror editor. Saved and synced
/// with the disk like a note: OpenDocument autosaves what's typed, and a change from
/// an agent shows up in place. HTML files stay pages (HTMLViewerController).
@MainActor
final class CodeEditorController: NSObject, DocumentViewController, WKNavigationDelegate, WKScriptMessageHandler {
    let webView: EditorWebView
    private let document: OpenDocument
    private let messageProxy = WeakMessageHandler()
    private var subscriptions: Set<AnyCancellable> = []
    private(set) var isReady = false
    var onReady: (() -> Void)?

    init(document: OpenDocument) {
        self.document = document
        let config = WKWebViewConfiguration()
        config.userContentController.add(messageProxy, name: "contentChanged")
        config.userContentController.add(messageProxy, name: "editorReady")
        webView = EditorWebView(frame: .zero, configuration: config)
        super.init()
        messageProxy.target = self
        webView.navigationDelegate = self
        webView.fileURL = { [document] in document.url }
        document.onReload = { [weak self] in
            guard let self else { return }
            webView.evaluateJavaScript("window.setCode(\(jsonString(document.text)))")
        }
        ThemeSettings.shared.objectWillChange
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.applyTheme() }
            .store(in: &subscriptions)

        let webDir = Bundle.module.url(forResource: "Web", withExtension: nil)!
        webView.loadFileURL(webDir.appendingPathComponent("code.html"), allowingReadAccessTo: webDir)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyTheme()
        let ext = document.url?.pathExtension.lowercased() ?? ""
        webView.evaluateJavaScript("window.initCode(\(jsonString(document.text)), \(jsonString(ext)))")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    private func applyTheme() {
        let vars = ThemeSettings.shared.cssVariables
        let script = ["--color-primary", "--font-mono"].compactMap { key in
            vars[key].map { "s.setProperty(\(jsonString(key)), \(jsonString($0)));" }
        }.joined()
        webView.evaluateJavaScript("(s => { \(script) })(document.documentElement.style)")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.name {
        case "contentChanged":
            guard let text = message.body as? String else { return }
            document.textChanged(text)
        case "editorReady":
            isReady = true
            onReady?()
            onReady = nil
        default:
            break
        }
    }
}
