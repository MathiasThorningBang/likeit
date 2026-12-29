import AppKit
import Combine
import SwiftUI
import WebKit

/// What the buttons of an .html tab show and do.
@MainActor
final class PageTabState: ObservableObject {
    @Published var viewport: PageViewport
    @Published var annotating = false
    /// The panel is hidden and there are notes: a button in the corner brings it back.
    @Published var showsPanelButton = false
    @Published var openNotes = 0
    @Published var room = PageButtons.Room.full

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
    private let page: WKWebView
    /// What shows of the page: its rounded corners, and its size on the way to another.
    private let clip = PageClip()
    private let device = DeviceBackdrop()
    /// The size on screen: `state.viewport`, once the change to it has begun.
    private var shown: PageViewport
    /// Counts the changes, so a new one takes over from the one before.
    private var change = 0
    private var fading: NSView?
    private let buttons: NSHostingView<PageButtons>
    private let panelButton: NSHostingView<ShowPanelButton>
    private var subscription: AnyCancellable?

    /// The annotations, while they show.
    var panel: NSView? {
        didSet {
            guard panel !== oldValue else { return }
            if let oldValue { hide(oldValue) }
            if let panel {
                // Under the buttons, which a narrow tab has over it.
                if panel.superview !== self { addSubview(panel, positioned: .below, relativeTo: buttons) }
                panel.isHidden = false
            }
            needsLayout = true
        }
    }

    /// The keyboard may be in the panel (its toggle, its last note's Delete): the page has it then.
    private func hide(_ panel: NSView) {
        if let focused = window?.firstResponder as? NSView, focused.isDescendant(of: panel) {
            window?.makeFirstResponder(page)
        }
        panel.isHidden = true
    }

    /// The tab is on screen again.
    var onShow: (() -> Void)?

    override func viewDidUnhide() {
        super.viewDidUnhide()
        onShow?()
    }

    /// Before the page gets a new size: its zoom.
    var onZoom: ((CGFloat) -> Void)?

    init(page: WKWebView, state: PageTabState) {
        self.page = page
        self.state = state
        shown = state.viewport
        buttons = NSHostingView(rootView: PageButtons(state: state))
        panelButton = NSHostingView(rootView: ShowPanelButton(state: state))
        super.init(frame: .zero)
        clip.addSubview(page)
        [device, clip, buttons, panelButton].forEach(addSubview)
        // objectWillChange comes before the change; layout runs after it.
        subscription = state.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.needsLayout = true
                if state.viewport != self.target { self.changeViewport() }
            }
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
        endChange()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let layout = PageLayout(tab: bounds.size, viewport: shown, showsPanel: panel != nil)
        let room = PageButtons.Room(width: layout.stage.width)
        if state.room != room { state.room = room }

        onZoom?(layout.zoom)
        if clip.frame != layout.page { clip.frame = layout.page }
        if page.frame != clip.bounds { page.frame = clip.bounds }
        clip.layer?.cornerRadius = shown == .desktop ? 0 : DeviceBackdrop.radius
        device.isHidden = shown == .desktop && fading == nil
        device.alphaValue = shown == .desktop ? 0 : 1
        device.frame = layout.page.insetBy(dx: -1, dy: -1)
        panel?.frame = layout.panel
        // Over the page it would cover what's being annotated, and the box for the note.
        if let panel {
            if layout.panelIsOver && state.annotating { hide(panel) } else { panel.isHidden = false }
        }

        let size = buttons.fittingSize
        buttons.frame = CGRect(x: ((layout.stage.width - size.width) / 2).rounded(),
                               y: layout.stage.maxY - 16 - size.height, width: size.width, height: size.height)
        panelButton.isHidden = !state.showsPanelButton
        let corner = panelButton.fittingSize
        panelButton.frame = CGRect(x: layout.stage.maxX - 8 - corner.width, y: 8, width: corner.width, height: corner.height)
    }

    // MARK: From one size to another

    /// As the sidebar opens (FileSidebar.motion), and under 300 ms (likeit/MOTION.md).
    private static let duration = 0.28
    private static let curve = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
    /// The size being changed to; differs from `shown` while the page is photographed.
    private lazy var target = shown

    /// The page is laid out once, at its new size, under a picture of it at the old one that
    /// fades while the frame moves. Laying it out on every frame would stutter.
    private func changeViewport() {
        target = state.viewport
        change += 1
        let current = change
        guard window != nil, !isHiddenOrHasHiddenAncestor else { return apply(nil) }
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = false
        page.takeSnapshot(with: config) { [weak self] image, _ in
            guard let self, change == current, shown != target else { return }
            apply(image)
        }
        // A page too busy to be photographed changes without it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, change == current, shown != target else { return }
            apply(nil)
        }
    }

    private func apply(_ picture: NSImage?) {
        // From where it is, also in the middle of the last change.
        let was = clip.layer?.presentation().map { ($0.position, $0.bounds.size, $0.cornerRadius) }
        let deviceWas = device.isHidden ? 0 : device.layer?.presentation()?.opacity ?? 1
        let size = page.frame.size
        endChange()
        shown = target
        let ghost = picture.map { PagePicture(image: $0) }
        if let ghost { clip.addSubview(ghost) }
        fading = ghost
        needsLayout = true
        layoutSubtreeIfNeeded()
        guard let ghost, let was, let clipLayer = clip.layer, let deviceLayer = device.layer, let ghostLayer = ghost.layer else { return }
        // Centered over the page's middle and level with its top, as the page itself.
        ghost.frame = CGRect(x: (clip.bounds.width - size.width) / 2, y: 0, width: size.width, height: size.height)

        let current = change
        CATransaction.begin()
        CATransaction.setAnimationDuration(Self.duration)
        CATransaction.setAnimationTimingFunction(Self.curve)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.change == current else { return }
                self.endChange()
                self.needsLayout = true
            }
        }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let (position, from, radius) = was
            // The bounds' origin keeps the page centered in the frame while its width changes.
            clipLayer.animate("position", from: position)
            clipLayer.animate("bounds", from: CGRect(origin: CGPoint(x: (clip.bounds.width - from.width) / 2, y: 0), size: from))
            clipLayer.animate("cornerRadius", from: radius)
            deviceLayer.animate("position", from: CGPoint(x: position.x - 1, y: position.y - 1))
            deviceLayer.animate("bounds", from: CGRect(x: 0, y: 0, width: from.width + 2, height: from.height + 2))
        }
        deviceLayer.animate("opacity", from: deviceWas)
        // Whole until WebKit has drawn the page at its new size, a few frames later.
        ghost.alphaValue = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.beginTime = ghostLayer.convertTime(CACurrentMediaTime(), from: nil) + 0.06
        fade.duration = Self.duration - 0.06
        fade.fillMode = .backwards
        ghostLayer.add(fade, forKey: "opacity")
        CATransaction.commit()
    }

    /// At its end, or cut short by a new size of the tab.
    private func endChange() {
        fading?.removeFromSuperview()
        fading = nil
        for layer in [clip.layer, device.layer] {
            for key in ["position", "bounds", "cornerRadius", "opacity"] { layer?.removeAnimation(forKey: key) }
        }
    }
}

private extension CALayer {
    /// From a value to the one the layer has, with the transaction's duration and curve.
    func animate(_ key: String, from value: Any) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = value
        add(animation, forKey: key)
    }
}

private final class PageClip: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor(Theme.background).cgColor
    }
}

/// The page as it was, over the page as it is. Clicks go through it.
private final class PagePicture: NSView {
    init(image: NSImage) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contents = image
        layer?.contentsGravity = .resize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Behind a device's page: its outline and shadow, which the page's own layer would clip.
private final class DeviceBackdrop: NSView {
    static let radius: CGFloat = 8

    override var wantsUpdateLayer: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Self.radius + 1
        // The view's, not the layer's: AppKit writes its own over a layer's shadow.
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.15)
        shadow.shadowBlurRadius = 20
        shadow.shadowOffset = CGSize(width: 0, height: -8)
        self.shadow = shadow
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateLayer() {
        layer?.backgroundColor = NSColor(Theme.border).cgColor
    }
}

/// Desktop, Tablet, Mobile, and Reload and Annotate.
struct PageButtons: View {
    /// What there's room for: words on all of them, on Reload and Annotate, or icons only.
    enum Room {
        case full, short, icons

        init(width: CGFloat) {
            self = width >= 540 ? .full : width >= 340 ? .short : .icons
        }
    }

    @ObservedObject var state: PageTabState
    @Namespace private var segments
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(PageViewport.allCases) { viewport in
                    ViewportButton(viewport: viewport, isOn: state.viewport == viewport, showsLabel: state.room == .full,
                                   segments: segments) {
                        state.viewport = viewport
                    }
                }
            }
            // The chosen one slides along with the page.
            .animation(reduceMotion ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: 0.28), value: state.viewport)
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.muted))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Viewport")
            Theme.border.frame(width: 1, height: 18).padding(.horizontal, 4)
            PageToolButton(title: "Reload", key: "⌘R", symbol: "arrow.clockwise", showsLabel: state.room != .icons,
                           isOn: false, action: state.reload)
            PageToolButton(title: "Annotate", key: "A", symbol: "text.bubble", showsLabel: state.room != .icons,
                           isOn: state.annotating, action: state.annotate)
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
    let showsLabel: Bool
    let segments: Namespace.ID
    let action: () -> Void
    @StateObject private var hover = HoverState()
    @Environment(\.colorScheme) private var colorScheme

    private var help: String {
        guard let size = viewport.size else { return viewport.label }
        return "\(viewport.label) (\(Int(size.width)) × \(Int(size.height)))"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: viewport.symbol).font(.app(size: 13))
                if showsLabel { Text(viewport.label).font(.app(size: 13, weight: .medium)) }
            }
            .foregroundStyle(isOn || hover.isHovered ? Theme.foreground : Theme.secondaryForeground)
            .padding(.horizontal, showsLabel ? 10 : 8)
            .frame(height: 24)
            .background {
                if isOn {
                    // Raised from its muted ground, as .vp-seg .on in likeit/screens/window/viewport.css.
                    RoundedRectangle(cornerRadius: 5).fill(Theme.background)
                        .overlay(RoundedRectangle(cornerRadius: 5).fill(Theme.foreground.opacity(colorScheme == .dark ? 0.16 : 0)))
                        .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                        .matchedGeometryEffect(id: "chosen", in: segments)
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
    let symbol: String
    let showsLabel: Bool
    let isOn: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if showsLabel {
                    Text(title).font(.app(size: 13))
                    Text(key).font(.appMono(size: 12))
                        .foregroundStyle(isOn ? ThemeSettings.shared.accent : Theme.mutedForeground)
                } else {
                    Image(systemName: symbol).font(.app(size: 13))
                }
            }
            .foregroundStyle(isOn ? ThemeSettings.shared.accent : hover.isHovered ? Theme.foreground : Theme.secondaryForeground)
            .padding(.horizontal, showsLabel ? 10 : 7)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(
                isOn ? ThemeSettings.shared.accent.opacity(0.12) : hover.isHovered ? Theme.muted : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable(hover)
        .help("\(title) (\(key))")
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
        .accessibilityLabel(state.openNotes > 0 ? "Show annotations, \(state.openNotes) open" : "Show annotations")
    }
}
