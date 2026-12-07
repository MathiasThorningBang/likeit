import AppKit
import SwiftUI

/// The window's title bar, 40 px tall: a home tab, the open documents in one tinted
/// tray per project (its name first, then its tabs), drafts after them, and the
/// appearance and settings buttons on the right. The traffic lights sit over the left
/// edge (see MainWindowView), and empty bar space drags the window.
struct TabBarView: View {
    @ObservedObject var session: SessionModel
    @ObservedObject var theme = ThemeSettings.shared
    @StateObject private var drag = TabDragState()
    @StateObject private var groupDrag = GroupDragState()
    @StateObject private var groupUI = TabGroupUI()
    @Environment(\.colorScheme) private var colorScheme

    static let height: CGFloat = 40
    /// Room for the traffic lights on the left.
    private static let trafficLightWidth: CGFloat = 76
    private static let homeWidth: CGFloat = 44
    private static let maxTabWidth: CGFloat = 200
    private static let minTabWidth: CGFloat = 96
    private static let newBoardWidth: CGFloat = 36
    /// Between trays, and before the drafts.
    private static let trayGap: CGFloat = 6
    /// A tray's inner padding, leading and trailing.
    private static let trayLeading: CGFloat = 4
    private static let trayTrailing: CGFloat = 3
    /// Between a tray's name and tabs, and between drafts.
    private static let tabGap: CGFloat = 3

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.trafficLightWidth)
            HomeTab(isActive: session.activeDoc == nil && !session.showSettings) {
                session.showHome()
            }
            .frame(width: Self.homeWidth)
            GeometryReader { geo in
                let groups = session.tabGroups
                let drafts = session.ungroupedDocs
                let width = tabWidth(available: geo.size.width, groups: groups, drafts: drafts.count)
                HStack(spacing: 0) {
                    ForEach(groups) { group in
                        tray(group, tabWidth: width)
                    }
                    if !drafts.isEmpty {
                        HStack(spacing: Self.tabGap) {
                            ForEach(drafts) { doc in
                                tab(doc, group: nil, width: width)
                            }
                        }
                        .padding(.leading, Self.trayGap)
                    }
                    // Home has it all: new board, Next.js project, open, recents.
                    Button {
                        session.showHome()
                    } label: {
                        Image(systemName: "plus")
                            .font(.app(size: 13, weight: .medium))
                            .foregroundStyle(Theme.secondaryForeground)
                            .frame(width: Self.newBoardWidth, height: Self.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("New board, Next.js project or open a file")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .clipped()
            }
            HStack(spacing: 2) {
                TabBarButton(
                    systemImage: colorScheme == .dark ? "sun.max" : "moon",
                    help: colorScheme == .dark ? "Switch to light mode" : "Switch to dark mode"
                ) {
                    theme.appearance = colorScheme == .dark ? .light : .dark
                }
                TabBarButton(
                    systemImage: session.showSettings ? "gearshape.fill" : "gearshape",
                    help: "Settings (⌘,)",
                    isOn: session.showSettings
                ) {
                    session.showSettings.toggle()
                }
            }
            .padding(.horizontal, 10)
        }
        .frame(height: Self.height)
        .background(alignment: .bottom) {
            Rectangle().fill(Theme.border).frame(height: 1).allowsHitTesting(false)
        }
        .background(WindowDragArea())
        .background(Theme.tabBar)
    }

    /// One project's tray: its name, then its tabs unless it's folded, on a faint tint of its color.
    private func tray(_ group: TabGroup, tabWidth width: CGFloat) -> some View {
        let isDragged = groupDrag.folder == group.folder
        return HStack(spacing: Self.tabGap) {
            GroupLabel(session: session, group: group, ui: groupUI) {
                groupDrag.folder == nil && Date().timeIntervalSince(groupDrag.endedAt) > 0.3
            }
            .simultaneousGesture(reorderGroup(group.folder, tabWidth: width))
            if !group.isFolded {
                ForEach(group.docs) { doc in
                    tab(doc, group: group, width: width)
                }
            }
        }
        .padding(.leading, Self.trayLeading)
        .padding(.trailing, Self.trayTrailing)
        .frame(height: Self.height - 10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.group(group.color).opacity(0.10)))
        .padding(.leading, Self.trayGap)
        .offset(x: isDragged ? groupDrag.offset : 0)
        .zIndex(isDragged ? 1 : 0)
    }

    private func tab(_ doc: OpenDocument, group: TabGroup?, width: CGFloat) -> some View {
        DocumentTab(
            session: session,
            doc: doc,
            group: group,
            isActive: doc === session.activeDoc && !session.showSettings,
            editGroup: group.map { group in { groupUI.editing = group.folder } }
        )
        .frame(width: width)
        .offset(x: drag.doc === doc ? drag.offset : 0)
        .zIndex(drag.doc === doc ? 1 : 0)
        .simultaneousGesture(reorder(doc, width: width + Self.tabGap))
    }

    /// The dragged tab follows the pointer and swaps with a neighbor once it's
    /// halfway over it; on release it settles into its place. Tabs stay in their group.
    private func reorder(_ doc: OpenDocument, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                if drag.doc !== doc {
                    drag.doc = doc
                    drag.shift = 0
                }
                var offset = value.translation.width - drag.shift
                while abs(offset) > width / 2 {
                    let step = offset > 0 ? 1 : -1
                    guard session.moveTab(doc, by: step) else { break }
                    drag.shift += CGFloat(step) * width
                    offset -= CGFloat(step) * width
                }
                drag.offset = offset
            }
            .onEnded { _ in
                withAnimation(.easeOut(duration: 0.18)) { drag.offset = 0 }
                drag.doc = nil
            }
    }

    /// Dragging a group's name moves the whole tray past its neighbours, swapping once
    /// it's halfway over one, like a tab.
    private func reorderGroup(_ folder: URL, tabWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                if groupDrag.folder != folder {
                    groupDrag.folder = folder
                    groupDrag.shift = 0
                }
                var offset = value.translation.width - groupDrag.shift
                while offset != 0 {
                    let step = offset > 0 ? 1 : -1
                    let groups = session.tabGroups
                    guard let index = groups.firstIndex(where: { $0.folder == folder }),
                          groups.indices.contains(index + step) else { break }
                    let neighbour = trayWidth(groups[index + step], tabWidth: tabWidth)
                    guard abs(offset) > neighbour / 2, session.moveGroup(folder, by: step) else { break }
                    groupDrag.shift += CGFloat(step) * neighbour
                    offset -= CGFloat(step) * neighbour
                }
                groupDrag.offset = offset
            }
            .onEnded { _ in
                withAnimation(.easeOut(duration: 0.18)) { groupDrag.offset = 0 }
                groupDrag.folder = nil
                groupDrag.endedAt = Date()
            }
    }

    /// A tray's width with its leading gap, from its label's measured width.
    private func trayWidth(_ group: TabGroup, tabWidth: CGFloat) -> CGFloat {
        let label = groupUI.labelWidths[group.folder] ?? 80
        let tabs = group.isFolded ? 0 : CGFloat(group.docs.count) * (tabWidth + Self.tabGap)
        return Self.trayGap + Self.trayLeading + label + tabs + Self.trayTrailing
    }

    /// Tabs share the space left after the trays' names and padding, the drafts' gaps and
    /// the new-board button; they shrink as more open, down to a minimum.
    private func tabWidth(available: CGFloat, groups: [TabGroup], drafts: Int) -> CGFloat {
        let shown = groups.filter { !$0.isFolded }.reduce(0) { $0 + $1.docs.count } + drafts
        let fixed = groups.reduce(CGFloat(0)) { $0 + trayWidth($1, tabWidth: 0) }
            + (drafts > 0 ? Self.trayGap + CGFloat(drafts - 1) * Self.tabGap : 0)
            + Self.newBoardWidth
        let width = (available - fixed) / CGFloat(max(shown, 1))
        return min(Self.maxTabWidth, max(Self.minTabWidth, width))
    }
}

/// Pointer-over state for a control. An observable object rather than @State,
/// which needs Xcode's SwiftUI macro plugin and doesn't build with the Command Line Tools.
@MainActor
final class HoverState: ObservableObject {
    @Published var isHovered = false
}

extension View {
    /// Something you can click: the pointing-hand cursor over it, and its hover state.
    func clickable(_ hover: HoverState? = nil) -> some View {
        modifier(Clickable(hover: hover))
    }
}

/// Continuous hover rather than onHover, which can report enter and exit over and over
/// while the view under the pointer redraws; it only publishes real changes.
private struct Clickable: ViewModifier {
    let hover: HoverState?

    func body(content: Content) -> some View {
        let tracked = content.onContinuousHover { phase in
            let inside = if case .active = phase { true } else { false }
            if let hover, hover.isHovered != inside { hover.isHovered = inside }
        }
        if #available(macOS 15, *) {
            tracked.pointerStyle(.link)
        } else {
            tracked.onHover { $0 ? NSCursor.pointingHand.push() : NSCursor.pop() }
        }
    }
}

/// The active tab takes the content color and merges with the page below it;
/// the others sit on the bar with a 1 px separator on their leading edge.
private struct TabChrome: ViewModifier {
    let isActive: Bool
    let isHovered: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxHeight: .infinity)
            .background(isActive ? Theme.background : (isHovered ? Theme.foreground.opacity(0.04) : .clear))
            .overlay(alignment: .leading) {
                if !isActive {
                    Rectangle().fill(Theme.border).frame(width: 1)
                }
            }
    }
}

private struct HomeTab: View {
    let isActive: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: "house")
                .font(.app(size: 15))
                .foregroundStyle(isActive ? Theme.foreground : Theme.secondaryForeground)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(TabChrome(isActive: isActive, isHovered: hover.isHovered))
        .onHover { hover.isHovered = $0 }
        .help("Home (⌘⇧H)")
        .accessibilityLabel("Home")
    }
}

/// The tab being dragged, how far it's off its place, and how far its swaps moved it.
@MainActor
final class TabDragState: ObservableObject {
    @Published var doc: OpenDocument?
    @Published var offset: CGFloat = 0
    var shift: CGFloat = 0
}

/// A tab's new name while it's being typed; nil when not renaming.
@MainActor
final class RenameState: ObservableObject {
    @Published var text: String?
}

/// A document's tab, 26 pt on its group's tray: a faint tint of the group's color, the
/// active one raised on the page color. Drafts have no group and use a neutral tint.
/// The close button shows on the active tab and on hover. Double-click renames it,
/// dragging moves it within its group, and a one-color symbol says what type it is.
private struct DocumentTab: View {
    @ObservedObject var session: SessionModel
    @ObservedObject var doc: OpenDocument
    let group: TabGroup?
    let isActive: Bool
    /// Opens the group's editor under its name; nil for drafts.
    let editGroup: (() -> Void)?
    @StateObject private var hover = HoverState()
    @StateObject private var rename = RenameState()
    @FocusState private var renameFocused: Bool

    var body: some View {
        ZStack(alignment: .trailing) {
            Button {
                session.focus(doc)
            } label: {
                HStack(spacing: 6) {
                    TabTypeIcon(ext: ext, isActive: isActive)
                    if rename.text != nil {
                        TextField("", text: Binding(get: { rename.text ?? "" }, set: { rename.text = $0 }))
                            .textFieldStyle(.plain)
                            .font(.app(size: 13, weight: .medium))
                            .focused($renameFocused)
                            .onSubmit(commitRename)
                            .onExitCommand { rename.text = nil }
                            .onChange(of: renameFocused) { _, focused in if !focused { commitRename() } }
                    } else {
                        Text(title)
                            .font(.app(size: 13, weight: isActive ? .medium : .regular))
                            .foregroundStyle(isActive || hover.isHovered ? Theme.foreground : Theme.foreground.opacity(0.72))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if let devServer {
                        Text(devServer)
                            .font(.appMono(size: 12))
                            .foregroundStyle(Theme.mutedForeground)
                            .lineLimit(1)
                            .layoutPriority(-1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 8)
                .padding(.trailing, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture(count: 2).onEnded { startRename() })

            TabCloseButton(title: title) { session.close(doc) }
                .opacity(isActive || hover.isHovered ? 1 : 0)
                .allowsHitTesting(isActive || hover.isHovered)
                .padding(.trailing, 4)
        }
        .frame(height: 26)
        .background { background }
        .onHover { hover.isHovered = $0 }
        .contextMenu {
            Button("Rename Tab") { startRename() }
                .disabled(doc.url == nil)
            Button("Show in Finder") {
                if let url = doc.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            .disabled(doc.url == nil)
            Button("Copy Path") {
                if let url = doc.url { AppModel.shared.copyPath(url) }
            }
            .disabled(doc.url == nil)
            if let group {
                Divider()
                Button("Edit Group…") { editGroup?() }
                Button("Close Group") { session.closeGroup(group.folder) }
            }
            Divider()
            Button("Close") { session.close(doc) }
            Button("Close Others") { session.closeOthers(doc) }
                .disabled(session.openDocs.count < 2)
        }
    }

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        if isActive {
            shape.fill(Theme.background)
                .shadow(color: .black.opacity(0.08), radius: 1, x: 0, y: 1)
                .overlay(shape.strokeBorder(Theme.foreground.opacity(0.08), lineWidth: 0.5))
        } else if let group {
            shape.fill(Theme.group(group.color).opacity(hover.isHovered ? 0.16 : 0.09))
        } else {
            shape.fill(Theme.foreground.opacity(hover.isHovered ? 0.08 : 0.04))
        }
    }

    /// Drafts have no URL and are markdown.
    private var ext: String { doc.url?.pathExtension.lowercased() ?? "md" }

    /// "localhost:3000" for a board of a running app: its first live frame's host.
    private var devServer: String? {
        guard ext == "canvas",
              let match = doc.text.firstMatch(of: #/"url"\s*:\s*"https?://((?:localhost|127\.0\.0\.1):\d+)/#)
        else { return nil }
        return String(match.1)
    }

    private var title: String { session.tabTitle(for: doc) }

    private func startRename() {
        guard doc.url != nil else { return }
        rename.text = title
        renameFocused = true
    }

    private func commitRename() {
        guard let text = rename.text, let url = doc.url else { return }
        rename.text = nil
        session.setTabTitle(text, for: url)
    }
}

/// A tab's close button: no background until the pointer is on it.
private struct TabCloseButton: View {
    let title: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.app(size: 10, weight: .semibold))
                .foregroundStyle(Theme.mutedForeground)
                .frame(width: 18, height: 18)
                .background(RoundedRectangle(cornerRadius: 4).fill(hover.isHovered ? Theme.muted : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable(hover)
        .help("Close tab (⌘W)")
        .accessibilityLabel("Close \(title)")
    }
}

/// Dark/light and settings buttons on the right of the bar, 30 × 26 like the mock.
private struct TabBarButton: View {
    let systemImage: String
    let help: String
    var isOn = false
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.app(size: 15))
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.secondaryForeground))
                .frame(width: 30, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover.isHovered ? Theme.muted : .clear))
        }
        .buttonStyle(.plain)
        .clickable(hover)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Empty bar space moves the window like a native title bar; double-click zooms it.
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ nsView: DragView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.zoom(nil)
            } else {
                super.mouseDown(with: event)
            }
        }
    }
}
