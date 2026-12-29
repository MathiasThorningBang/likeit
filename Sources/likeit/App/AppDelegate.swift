import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appearanceObservation: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ThemeSettings.shared.applyAppearance()
        followAppearanceInDock()
        AgentTools.install()
        UpdateChecker.shared.start()
        UsageData.shared.start()
    }

    /// LaunchServices entry point: Finder double-click, Open With, drag to Dock, and
    /// likeit://show links from `likeit show`. (With a single Window scene, SwiftUI does not
    /// deliver file opens via onOpenURL — the delegate route is the reliable one.)
    func application(_ application: NSApplication, open urls: [URL]) {
        for link in urls where link.scheme == "likeit" { AppModel.shared.show(link) }
        let files = urls.filter { $0.scheme != "likeit" }
        if !files.isEmpty { AppModel.shared.open(files) }
    }

    /// Dock-icon click: the main window comes forward, also when it was closed, minimized or
    /// is fullscreen on another Space. `flag` isn't asked: it's true for the snapshot window
    /// off screen too, and then nothing happened.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppModel.shared.bringWindowFront()
        return false
    }

    /// The Dock icon matches the app's light or dark mode while it runs, the setting's or the
    /// system's. Quit, the Dock shows the bundle's (light) AppIcon.icns.
    private func followAppearanceInDock() {
        updateDockIcon()
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.updateDockIcon() }
        }
    }

    private lazy var darkIcon = Bundle.main.image(forResource: "AppIconDark")

    private func updateDockIcon() {
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        NSApp.applicationIconImage = isDark ? darkIcon : nil
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A sign-in window's cookies go back to the frames first, or the login would be lost.
        // Asked again when that's done: waiting here would hold up the copying.
        if SignInWindow.hasUnreturned {
            Task {
                await SignInWindow.returnAll()
                sender.terminate(nil)
            }
            return .terminateCancel
        }
        // Restart now has already asked.
        if UpdateChecker.shared.takeRestartConfirmation() {
            AppModel.shared.session.flushAll()
            return .terminateNow
        }
        return AppModel.shared.prepareToTerminate() ? .terminateNow : .terminateCancel
    }
}
