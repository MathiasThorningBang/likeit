import AppKit
import WebKit

/// "Sign in…" on a live page: the app in an ordinary web view that may use the internet, as
/// in a browser. A login the frames can't reach (a hosted auth service, a redirect, a popup)
/// works here, and the frames load again after.
///
/// It has a website data store of its own, kept between sign-ins. What a page starts or keeps
/// there, a service worker above all, is out of the frames' reach: sharing their store, a
/// worker started here ran their pages' requests without their network rules. Only the dev
/// server's cookies go across: in when the window opens, back when it closes.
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
    /// The dev server's cookies are back with the frames, some time after `onClose`.
    var onReturn: (() -> Void)?
    /// The sign-in window first, then the popups its pages opened.
    private(set) var windows: [NSWindow] = []
    /// The page didn't load: asked for again, it's tried again.
    private(set) var failed = false
    private var errorPage: WKNavigation?
    /// Where the frames' cookies are.
    private let frames: WKWebsiteDataStore
    private let ownStore = WKWebsiteDataStore(forIdentifier: SignInWindow.storeID)
    /// The window has the frames' cookies: only then may its own go back over theirs.
    private var hasCookies = false

    private static let storeID = UUID(uuidString: "7E0B5C1A-3D52-4F4B-9C55-2B0A6E9D1F38")!
    /// Windows whose cookies aren't back yet, also closed ones.
    private static var unreturned: [SignInWindow] = []
    private static var copying: Task<Void, Never>?

    static var hasUnreturned: Bool { !unreturned.isEmpty }

    /// Before quitting: closes what's open and waits until the cookies are back.
    static func returnAll() async {
        for window in unreturned { window.close() }
        await copying?.value
    }

    /// One copy at a time, in the order asked: a window reopened at once gets what the one
    /// before it brought back.
    @discardableResult
    private static func inTurn(_ copy: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let before = copying
        let task = Task {
            await before?.value
            await copy()
        }
        copying = task
        return task
    }

    /// Makes `host`'s cookies in `target` those of `source`, with all they say: the values
    /// only pass through.
    static func copyCookies(of host: String, from source: WKHTTPCookieStore, to target: WKHTTPCookieStore) async {
        func ofHost(_ store: WKHTTPCookieStore) async -> [HTTPCookie] {
            // A cookie set with Domain=localhost is kept as .localhost.
            await store.allCookies().filter { $0.domain == host || $0.domain == ".\(host)" }
        }
        let cookies = await ofHost(source)
        let kept = Set(cookies.map { [$0.name, $0.domain, $0.path] })
        for cookie in await ofHost(target) where !kept.contains([cookie.name, cookie.domain, cookie.path]) {
            await target.deleteCookie(cookie)
        }
        for cookie in cookies { await target.setCookie(cookie) }
    }

    init(url: URL, frames: WKWebsiteDataStore, over parent: NSWindow?) {
        self.url = url
        self.frames = frames
        super.init()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = ownStore
        // Popups open on a click, as in a browser.
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = addWindow(config, size: NSSize(width: 480, height: 720), over: parent)
        (windows[0] as? BrowserWindow)?.host = Self.host(of: url)
        Self.unreturned.append(self)
        Self.inTurn { [self] in
            await Self.copyCookies(of: url.host() ?? "", from: frames.httpCookieStore, to: ownStore.httpCookieStore)
            hasCookies = true
            // Closed meanwhile: nothing to load.
            if !windows.isEmpty { webView.load(URLRequest(url: url)) }
        }
        Self.present(windows[0])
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
        guard index == 0 else { return }
        onClose?()
        Self.inTurn { [self] in
            if hasCookies {
                await Self.copyCookies(of: url.host() ?? "", from: ownStore.httpCookieStore, to: frames.httpCookieStore)
            }
            Self.unreturned.removeAll { $0 === self }
            onReturn?()
        }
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
