import AppKit
import WebKit

/// "Sign in…" on a live page: the app in an ordinary web view that may use the internet, as
/// in a browser, on the data store the board's frames use. A login the frames can't reach
/// (a hosted auth service, a redirect, a popup) works here, and the frames load again after.
///
/// Unlike every other web view in likeit this one has no network rules, so it gets nothing of
/// the app's: no message handlers, URL schemes or files. Only the user opens it.
@MainActor
final class SignInWindow: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    /// How a window gets on screen. Tests keep theirs off it.
    static var present: (NSWindow) -> Void = { $0.makeKeyAndOrderFront(nil) }

    let url: URL
    /// The window and its popups are gone.
    var onClose: (() -> Void)?
    /// The sign-in window first, then the popups its pages opened.
    private(set) var windows: [NSWindow] = []
    /// The page didn't load: asked for again, it's tried again.
    private(set) var failed = false
    private var errorPage: WKNavigation?

    init(url: URL, store: WKWebsiteDataStore, over parent: NSWindow?) {
        self.url = url
        super.init()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        // Popups open on a click, as in a browser.
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        // No service or shared workers. WebKit runs them in a process of their own that keeps
        // the network rules of whoever started it: started from here, a live frame's worker
        // would reach the internet. (The other way round, this window's was blocked anyway.)
        Self.turnOffWorkers(config.preferences)
        // Also out of pages' sight.
        config.userContentController.addUserScript(WKUserScript(
            source: "delete Navigator.prototype.serviceWorker; delete window.SharedWorker",
            injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let webView = addWindow(config, size: NSSize(width: 480, height: 720), over: parent)
        (windows[0] as? BrowserWindow)?.host = Self.host(of: url)
        webView.load(URLRequest(url: url))
        Self.present(windows[0])
    }

    /// WebKit has no public switch for them: this is the one Safari's feature flags use. It
    /// holds for every frame, popup and worker of the window. False when it's gone: no window then.
    @discardableResult
    static func turnOffWorkers(_ preferences: WKPreferences) -> Bool {
        let list = NSSelectorFromString("_features"), set = NSSelectorFromString("_setEnabled:forFeature:")
        let type: AnyObject = WKPreferences.self
        guard type.responds(to: list), preferences.responds(to: set),
              let features = type.perform(list)?.takeUnretainedValue() as? [NSObject] else { return false }
        typealias Setter = @convention(c) (NSObject, Selector, Bool, NSObject) -> Void
        let setEnabled = unsafeBitCast(preferences.method(for: set), to: Setter.self)
        let workers = features.filter { ["ServiceWorkersEnabled", "SharedWorkerEnabled"].contains($0.value(forKey: "key") as? String) }
        for feature in workers { setEnabled(preferences, set, false, feature) }
        return workers.count == 2
    }

    func show() { Self.present(windows[0]) }

    func close() { windows.first?.close() }

    /// Web pages only: a link to another app, mail or a file goes nowhere.
    static func allows(_ url: URL) -> Bool {
        ["http", "https", "about"].contains(url.scheme?.lowercased() ?? "")
    }

    /// What the title says: where a password goes. Another alphabet's host stays in punycode,
    /// so it can't pass for a familiar one.
    static func host(of url: URL) -> String {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              // Never the whole address: a page chooses what follows about:blank.
              let host = parts.encodedHost, !host.isEmpty else { return "about:blank" }
        return parts.port.map { "\(host):\($0)" } ?? host
    }

    private func addWindow(_ config: WKWebViewConfiguration, size: NSSize, over parent: NSWindow?) -> WKWebView {
        let webView = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        let window = BrowserWindow(contentRect: NSRect(origin: .zero, size: size),
                                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                   backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.contentView = webView
        window.delegate = self
        window.minSize = NSSize(width: 320, height: 320)
        window.host = "about:blank"
        if let parent {
            window.setFrameOrigin(NSPoint(x: parent.frame.midX - window.frame.width / 2,
                                          y: parent.frame.midY - window.frame.height / 2))
        } else {
            window.center()
        }
        windows.append(window)
        return webView
    }

    func windowDidResize(_ notification: Notification) {
        (notification.object as? BrowserWindow)?.fitTitle()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let index = windows.firstIndex(of: window) else { return }
        let closing = index == 0 ? windows : [window]
        windows.removeAll { closing.contains($0) }
        for closed in closing {
            // A page's alert() still waits for its answer: WebKit must get one.
            if let sheet = closed.attachedSheet { closed.endSheet(sheet) }
            (closed.contentView as? WKWebView)?.stopLoading()
            if closed !== window { closed.close() }
            // Nothing runs on in a closed window: no sound, no requests.
            closed.contentView = nil
        }
        if index == 0 { onClose?() }
    }

    // MARK: - Pages

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        // A page may build an embedded frame from data: or blob:; the window itself may not.
        let embedded = action.targetFrame?.isMainFrame == false && ["data", "blob"].contains(url.scheme)
        return Self.allows(url) || embedded ? .allow : .cancel
    }

    /// The title follows what is on screen, not where a page says it is going.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let url = webView.backForwardList.currentItem?.url ?? webView.url else { return }
        (webView.window as? BrowserWindow)?.host = Self.host(of: url)
        if webView.window === windows.first, navigation != errorPage { failed = false }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let error = error as NSError
        // Cancelled, or a load WebKit turned into something else: the page there stays.
        guard error.code != NSURLErrorCancelled, error.domain != "WebKitErrorDomain",
              let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL, Self.allows(url) else { return }
        if webView.window === windows.first { failed = true }
        let reason = error.localizedDescription
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        let page = webView.loadSimulatedRequest(URLRequest(url: url), responseHTML: """
            <meta name=color-scheme content='light dark'>
            <p style='font: 16px system-ui; padding: 32px'>This page couldn't be opened. \(reason)</p>
            """)
        if webView.window === windows.first { errorPage = page }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    // MARK: - Popups and dialogs

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // window.open() with no address is a blank page the opener fills in or sends on.
        if let url = action.request.url, !url.absoluteString.isEmpty, !Self.allows(url) { return nil }
        let size = NSSize(width: max(320, windowFeatures.width?.doubleValue ?? 480),
                          height: max(320, windowFeatures.height?.doubleValue ?? 640))
        // WebKit's configuration, the opener's: the popup keeps window.opener and the store.
        let popup = addWindow(configuration, size: size, over: webView.window)
        Self.present(windows[windows.count - 1])
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        webView.window?.close()
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(message, in: webView, from: frame, buttons: ["OK"])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await ask(message, in: webView, from: frame, buttons: ["OK", "Cancel"]) == .alertFirstButtonReturn
    }

    /// A login page's alert() ("wrong password"), headed by the site that says it.
    private func ask(_ message: String, in webView: WKWebView, from frame: WKFrameInfo,
                     buttons: [String]) async -> NSApplication.ModalResponse {
        guard let window = webView.window, window.attachedSheet == nil else { return .cancel }
        let alert = NSAlert()
        alert.messageText = "\(frame.securityOrigin.host) says"
        alert.informativeText = message
        for button in buttons { alert.addButton(withTitle: button) }
        // The sheet is the key window: without this ⌘W goes on to Close File.
        alert.window.contentView?.addSubview(IgnoreCloseShortcut())
        return await alert.beginSheetModal(for: window)
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }
}

/// ⌘W closes this window. The app's Close File would close the board's tab behind it.
private final class BrowserWindow: NSWindow {
    var host = "" {
        didSet { fitTitle() }
    }

    /// A title is cut at its end, which would hide whose site a long host is. It's cut at
    /// the front instead.
    func fitTitle() {
        let room = frame.width - 110 // the buttons and margins
        let font = NSFont.titleBarFont(ofSize: 0)
        var shown = host.suffix(300) // more than any title holds
        var text = String(shown)
        while !shown.isEmpty, (text as NSString).size(withAttributes: [.font: font]).width > room {
            shown = shown.dropFirst()
            text = "…\(shown)"
        }
        title = text
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.isCloseShortcut {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class IgnoreCloseShortcut: NSView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool { event.isCloseShortcut }
}

private extension NSEvent {
    /// ⌘W, also with Caps Lock on, as the menu has it.
    var isCloseShortcut: Bool {
        modifierFlags.intersection([.command, .shift, .option, .control]) == .command
            // As the menu has it: on a Russian or Greek layout ⌘ types the Latin letter.
            && characters(byApplyingModifiers: .command)?.lowercased() == "w"
    }
}
