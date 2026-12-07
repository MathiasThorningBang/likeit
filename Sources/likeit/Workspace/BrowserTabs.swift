import AppKit

/// The URLs in the active tab of every window of each running browser, so a board can
/// show which of its live frames the user has open there. Asked through AppleScript
/// (macOS asks the user once per browser); a browser that isn't running is never launched.
@MainActor
enum BrowserTabs {
    private static let browsers: [(id: String, tab: String)] = [
        ("com.google.Chrome", "active tab"),
        ("com.apple.Safari", "current tab"),
        ("company.thebrowser.Browser", "active tab"),
        ("com.brave.Browser", "active tab"),
        ("com.microsoft.edgemac", "active tab"),
    ]
    private static let queue = DispatchQueue(label: "likeit.BrowserTabs")
    private static var current: [String] = []
    private static var asking = false
    private static var lastAsked = Date.distantPast
    /// Browsers the user said no to: not asked again this session.
    private static var denied: Set<String> = []

    /// Compiled once per browser: compiling takes seconds, running the script milliseconds.
    /// Only touched on `queue`.
    nonisolated(unsafe) private static var scripts: [String: NSAppleScript] = [:]

    /// The last known URLs; starts a new lookup when that one is a second old.
    /// AppleScript runs off the main thread, since the first call waits for the permission prompt.
    static func frontURLs() -> [String] {
        guard !asking, Date().timeIntervalSince(lastAsked) > 0.9 else { return current }
        let running = browsers.filter { browser in
            !denied.contains(browser.id)
                && !NSRunningApplication.runningApplications(withBundleIdentifier: browser.id).isEmpty
        }
        guard !running.isEmpty else {
            current = []
            return current
        }
        asking = true
        lastAsked = Date()
        queue.async {
            var urls: [String] = []
            var refused: [String] = []
            for browser in running {
                let script = scripts[browser.id] ?? {
                    let script = NSAppleScript(source: """
                        tell application id "\(browser.id)" to return URL of \(browser.tab) of every window
                        """)!
                    scripts[browser.id] = script
                    return script
                }()
                var error: NSDictionary?
                let result = script.executeAndReturnError(&error)
                // A list of URLs, one per window (Safari gives missing value for an empty one).
                for i in stride(from: 1, through: max(result.numberOfItems, 0), by: 1) {
                    if let url = result.atIndex(i)?.stringValue { urls.append(url) }
                }
                // -1743: the user didn't allow likeit to control this browser.
                if (error?[NSAppleScript.errorNumber] as? Int) == -1743 { refused.append(browser.id) }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    asking = false
                    denied.formUnion(refused)
                    current = urls
                }
            }
        }
        return current
    }
}
