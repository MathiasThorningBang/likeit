import AppKit
import Combine
import WebKit

/// Shows an image file on a checkerboard: fitted to the window, a click for actual size.
/// The picture is an <img>, so an SVG's scripts and remote references never run.
/// Reloads when the file changes on disk, so an agent editing an icon can be followed.
@MainActor
final class ImageViewerController: NSObject, DocumentViewController, WKNavigationDelegate {
    let webView: EditorWebView
    private let url: URL
    private(set) var isReady = false
    var onReady: (() -> Void)?
    private var themeSubscription: AnyCancellable?

    init(document: OpenDocument, url: URL) {
        self.url = url
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalFileSchemeHandler(), forURLScheme: "mdfile")
        webView = EditorWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.fileURL = { [url] in url }
        document.onReload = { [weak self] in self?.reload() }
        themeSubscription = ThemeSettings.shared.objectWillChange
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }
        reload()
    }

    private func reload() {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(WKUserScript(
            source: PreviewRuntime.script(fragment: false),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        webView.loadHTMLString(page, baseURL: URL(string: "mdfile://")!)
    }

    private var page: String {
        var components = URLComponents()
        components.scheme = "mdfile"
        components.host = ""
        components.path = url.path
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        let isSVG = url.pathExtension.lowercased() == "svg"
        let src = components.url!.absoluteString
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        return """
        <!doctype html><meta charset="utf-8">
        <style>
        html, body { margin: 0; height: 100%; }
        body {
          display: flex; overflow: auto;
          background: var(--color-background);
          background-image: conic-gradient(var(--color-muted) 25%, transparent 0 50%, var(--color-muted) 0 75%, transparent 0);
          background-size: 16px 16px;
        }
        /* Auto margins center it, and unlike centering they never push a large image
           out of reach past the left or top edge. */
        img { display: block; margin: auto; padding: 32px 32px 64px; box-sizing: content-box; }
        .fit img { max-width: calc(100vw - 64px); max-height: calc(100vh - 96px); }
        .fit.svg img { width: calc(100vw - 64px); height: calc(100vh - 96px); object-fit: contain; }
        .zoomable { cursor: zoom-in; }
        .actual.zoomable { cursor: zoom-out; }
        .label {
          position: fixed; left: 50%; bottom: 16px; transform: translateX(-50%);
          padding: 4px 10px; border-radius: 999px; border: 1px solid var(--color-border);
          background: var(--color-background); color: var(--color-secondary-foreground);
          font: 12px var(--font-mono); white-space: nowrap;
        }
        </style>
        <body class="fit\(isSVG ? " svg" : "")">
        <img src="\(src)" alt="">
        <div class="label">\(size)</div>
        <script>
        const img = document.querySelector('img'), label = document.querySelector('.label')
        img.onload = () => {
          const w = img.naturalWidth, h = img.naturalHeight
          if (w && h) label.textContent = `${w} × ${h} · ${label.textContent}`
          // Only worth a click when actual size differs from what fits.
          const fits = w <= innerWidth - 64 && h <= innerHeight - 96
          if (w && h && (!fits || document.body.classList.contains('svg'))) document.body.classList.add('zoomable')
        }
        img.onerror = () => { label.textContent = "Couldn't show this image" }
        img.onclick = () => {
          if (!document.body.classList.contains('zoomable')) return
          document.body.classList.toggle('fit')
          document.body.classList.toggle('actual')
        }
        </script>
        """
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
}
