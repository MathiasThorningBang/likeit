import AppKit
import Combine
import SwiftUI

/// What the buttons of an .html tab show and do.
@MainActor
final class PageTabState: ObservableObject {
    @Published var viewport: PageViewport
    @Published var annotating = false
    /// The panel is hidden and there are notes: a button in the corner brings it back.
    @Published var showsPanelButton = false
    @Published var openNotes = 0
    /// No room for words on the viewport buttons.
    @Published var compact = false

    var reload: () -> Void = {}
    var annotate: () -> Void = {}
    var showPanel: () -> Void = {}

    init(viewport: PageViewport) {
        self.viewport = viewport
    }
}

/// An .html file's tab: its page, filling the tab or as a device on a gray ground, the
/// buttons in the middle under it, and its annotations beside it.
final class PageTabView: NSView {
    private let state: PageTabState
    private let page: NSView
    private let device = DeviceBackdrop()
    private let buttons: NSHostingView<PageButtons>
    private let panelButton: NSHostingView<ShowPanelButton>
    private var subscription: AnyCancellable?

    /// The annotations, while they show.
    var panel: NSView? {
        didSet {
            guard panel !== oldValue else { return }
            oldValue?.isHidden = true
            if let panel {
                if panel.superview !== self { addSubview(panel) }
                panel.isHidden = false
            }
            needsLayout = true
        }
    }

    /// Before the page gets a new size: its zoom.
    var onZoom: ((CGFloat) -> Void)?

    init(page: NSView, state: PageTabState) {
        self.page = page
        self.state = state
        buttons = NSHostingView(rootView: PageButtons(state: state))
        panelButton = NSHostingView(rootView: ShowPanelButton(state: state))
        super.init(frame: .zero)
        page.wantsLayer = true
        page.layer?.masksToBounds = true
        [device, page, buttons, panelButton].forEach(addSubview)
        // objectWillChange comes before the change; layout runs after it.
        subscription = state.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.needsLayout = true }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor(Theme.muted).cgColor
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let layout = PageLayout(tab: bounds.size, viewport: state.viewport, showsPanel: panel != nil)
        let compact = layout.stage.width < PageButtons.fullWidth
        if state.compact != compact { state.compact = compact }

        onZoom?(layout.zoom)
        if page.frame != layout.page { page.frame = layout.page }
        page.layer?.cornerRadius = state.viewport == .desktop ? 0 : DeviceBackdrop.radius
        device.isHidden = state.viewport == .desktop
        device.frame = layout.page.insetBy(dx: -1, dy: -1)
        panel?.frame = layout.panel

        let size = buttons.fittingSize
        buttons.frame = CGRect(x: ((layout.stage.width - size.width) / 2).rounded(),
                               y: layout.stage.maxY - 16 - size.height, width: size.width, height: size.height)
        panelButton.isHidden = !state.showsPanelButton
        let corner = panelButton.fittingSize
        panelButton.frame = CGRect(x: layout.stage.maxX - 8 - corner.width, y: 8, width: corner.width, height: corner.height)
    }
}

/// Behind a device's page: its outline and shadow, which the page's own layer would clip.
private final class DeviceBackdrop: NSView {
    static let radius: CGFloat = 8

    override var wantsUpdateLayer: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Self.radius + 1
        layer?.shadowOpacity = 0.08
        layer?.shadowRadius = 15
        layer?.shadowOffset = CGSize(width: 0, height: -8)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateLayer() {
        layer?.backgroundColor = NSColor(Theme.border).cgColor
    }
}

/// Desktop, Tablet, Mobile, and Reload and Annotate.
struct PageButtons: View {
    /// Narrower than this, the viewports are icons only.
    static let fullWidth: CGFloat = 540

    @ObservedObject var state: PageTabState

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(PageViewport.allCases) { viewport in
                    ViewportButton(viewport: viewport, isOn: state.viewport == viewport, compact: state.compact) {
                        state.viewport = viewport
                    }
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.muted))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Viewport")
            Theme.border.frame(width: 1, height: 18).padding(.horizontal, 4)
            PageToolButton(title: "Reload", key: "⌘R", help: "Reload (⌘R)", isOn: false, action: state.reload)
            PageToolButton(title: "Annotate", key: "A", help: "Annotate (A)", isOn: state.annotating, action: state.annotate)
                .accessibilityAddTraits(state.annotating ? .isSelected : [])
        }
        .fixedSize()
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.background))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border))
    }
}

private struct ViewportButton: View {
    let viewport: PageViewport
    let isOn: Bool
    let compact: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    private var help: String {
        guard let size = viewport.size else { return viewport.label }
        return "\(viewport.label) (\(Int(size.width)) × \(Int(size.height)))"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: viewport.symbol).font(.app(size: 13))
                if !compact { Text(viewport.label).font(.app(size: 13, weight: .medium)) }
            }
            .foregroundStyle(isOn || hover.isHovered ? Theme.foreground : Theme.secondaryForeground)
            .padding(.horizontal, compact ? 8 : 10)
            .frame(height: 24)
            .background {
                if isOn {
                    RoundedRectangle(cornerRadius: 5).fill(Theme.selectedSegment)
                        .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable(hover)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct PageToolButton: View {
    let title: String
    let key: String
    let help: String
    let isOn: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.app(size: 13))
                Text(key).font(.appMono(size: 12))
                    .foregroundStyle(isOn ? ThemeSettings.shared.accent : Theme.mutedForeground)
            }
            .foregroundStyle(isOn ? ThemeSettings.shared.accent : hover.isHovered ? Theme.foreground : Theme.secondaryForeground)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(
                isOn ? ThemeSettings.shared.accent.opacity(0.12) : hover.isHovered ? Theme.muted : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable(hover)
        .help(help)
        .accessibilityLabel(title)
    }
}

/// The hidden panel, minimized to its icon in the corner, with how many notes are open.
struct ShowPanelButton: View {
    @ObservedObject var state: PageTabState
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: state.showPanel) {
            HStack(spacing: 4) {
                Image(systemName: "sidebar.right").font(.app(size: 14))
                if state.openNotes > 0 {
                    Text("\(state.openNotes)")
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: Brand.onAccentHex))
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Capsule().fill(ThemeSettings.shared.accent))
                }
            }
            .foregroundStyle(hover.isHovered ? Theme.foreground : Theme.secondaryForeground)
            .padding(.horizontal, 6)
            .frame(minWidth: 28, minHeight: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.background))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border))
        }
        .buttonStyle(.plain)
        .clickable(hover)
        .fixedSize()
        .help("Show annotations")
        .accessibilityLabel("Show annotations")
    }
}
