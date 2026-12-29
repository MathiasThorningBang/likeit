import AppKit
import SwiftUI

/// Root of the single main window: the tab bar above the editor. The home tab
/// and Settings are overlays on the content.
struct MainWindowView: View {
    @ObservedObject var session = AppModel.shared.session
    @ObservedObject var theme = ThemeSettings.shared
    @ObservedObject var usage = UsageData.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The editor web views stay mounted at all times; the home tab and
        // Settings are overlays. Swapping the hierarchy itself would visibly
        // rebuild the whole window.
        ZStack {
            VStack(spacing: 0) {
                TabBarView(session: session)
                ZStack {
                    HStack(spacing: 0) {
                        if session.showFiles && session.activeDoc != nil && !session.showSettings {
                            FileSidebar(session: session)
                                .transition(reduceMotion ? .opacity : .move(edge: .leading))
                        }
                        WorkspaceEditorHost(session: session)
                    }
                    .clipped()
                    .ignoresSafeArea(edges: .bottom)
                    // The hidden sidebar, minimized to its icon in the editor's corner.
                    if !session.showFiles && session.activeDoc != nil && !session.showSettings {
                        SidebarToggle(help: "Show files", floating: true) { FileSidebar.setShown(true, in: session) }
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .topLeading)))
                    }
                    if session.activeDoc == nil {
                        HomeView(session: session)
                    }
                    if session.showSettings {
                        SettingsView { session.showSettings = false }
                            .background(Theme.background)
                    }
                }
            }
            .ignoresSafeArea(edges: .top)
            if let toast = session.toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.app(size: 13, weight: .medium))
                        .foregroundStyle(Theme.background)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Theme.foreground.opacity(0.92)))
                        // Above the buttons in the middle of an .html tab.
                        .padding(.bottom, session.activeDoc?.isHTML == true && !session.showSettings ? 72 : 20)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
            UpdateToast()
            if usage.isOn == nil {
                UsageDataPrompt(usage: usage)
                    .transition(.opacity)
            }
        }
        .tint(theme.accent)
        .animation(.easeInOut(duration: 0.18), value: session.toast)
        .animation(.easeOut(duration: 0.18), value: usage.isOn)
        .frame(minWidth: 640, minHeight: 400)
        .background(WindowAccessor { window in
            if session.window !== window { session.window = window }
            Self.centerTrafficLights(in: window)
        })
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            urls.forEach { AppModel.shared.open($0) }
            return true
        }
        .onAppear {
            AppModel.shared.showWindow = { openWindow(id: "main") }
            session.refreshFiles()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            // External renames/deletes become visible when the window regains focus.
            if (note.object as? NSWindow) === session.window {
                session.refreshFiles()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification)) { note in
            // AppKit lays the traffic lights out again on resize and fullscreen.
            if let window = note.object as? NSWindow, window === session.window {
                Self.centerTrafficLights(in: window)
            }
        }
    }

    /// The system puts the traffic lights for a 28 px title bar; this moves them
    /// to the middle of the 40 px tab bar.
    private static func centerTrafficLights(in window: NSWindow) {
        guard let content = window.contentView else { return }
        let top = content.convert(content.bounds, to: nil).maxY
        let centerY = top - TabBarView.height / 2
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(type), let container = button.superview else { continue }
            let center = container.convert(NSPoint(x: 0, y: centerY), from: nil).y
            button.setFrameOrigin(NSPoint(x: button.frame.minX, y: center - button.frame.height / 2))
        }
    }
}

/// Reports the hosting NSWindow once it exists — used to disallow native
/// tabbing and to drive window title/proxy icon from the session.
private struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window { onWindow(window) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window { onWindow(window) }
        }
    }
}
