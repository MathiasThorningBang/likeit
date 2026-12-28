import AppKit
import SwiftUI

/// The title bar's group state shared by labels and tabs: which group's editor is open
/// (a label shows it; a tab's context menu can open it) and each label's measured width.
@MainActor
final class TabGroupUI: ObservableObject {
    @Published var editing: URL?
    @Published var labelWidths: [URL: CGFloat] = [:]
}

/// The group being dragged by its name, how far it's off its place, and how far its
/// swaps moved it. `endedAt` keeps the click that ends a drag from folding the group.
@MainActor
final class GroupDragState: ObservableObject {
    @Published var folder: URL?
    @Published var offset: CGFloat = 0
    var shift: CGFloat = 0
    var endedAt = Date.distantPast
}

extension SessionModel {
    /// The name the user gave the tab, else the file's.
    func tabTitle(for doc: OpenDocument) -> String {
        doc.url.flatMap { tabTitles[$0.path] } ?? doc.url?.namedAfter.prettyName ?? doc.displayName
    }
}

/// A file's type as a one-color symbol; the group owns the bar's color.
struct TabTypeIcon: View {
    let ext: String
    var isActive = false

    var body: some View {
        Image(systemName: Self.symbol(for: ext))
            .font(.app(size: 12))
            .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.foreground.opacity(0.55)))
            .frame(width: 14)
    }

    static func symbol(for ext: String) -> String {
        switch ext {
        case _ where FolderScanner.markdownExtensions.contains(ext): "doc.text"
        case "html", "htm": "chevron.left.forwardslash.chevron.right"
        case "canvas": "rectangle.connected.to.line.below"
        case _ where FolderScanner.codeExtensions.contains(ext): "curlybraces"
        case _ where FolderScanner.imageExtensions.contains(ext): "photo"
        default: "doc"
        }
    }
}

/// A group's name at the start of its tray. Click folds or unfolds it, dragging moves the
/// group, right-click opens its editor, and hovering a folded one peeks at its hidden tabs.
struct GroupLabel: View {
    @ObservedObject var session: SessionModel
    let group: TabGroup
    @ObservedObject var ui: TabGroupUI
    /// False while a drag of this label is on or just ended.
    let canClick: () -> Bool
    @StateObject private var hover = HoverState()
    @StateObject private var peek = PeekState()

    private var isEditing: Bool { ui.editing == group.folder }

    var body: some View {
        let color = Theme.group(group.color)
        Button {
            guard canClick() else { return }
            peek.close()
            session.toggleFold(group.folder)
        } label: {
            HStack(spacing: 5) {
                Text(group.name)
                    .font(.app(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                if group.isFolded {
                    Text("\(group.docs.count)")
                        .font(.app(size: 12, weight: .semibold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Capsule().fill(color.opacity(0.22)))
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isEditing ? Theme.background : (hover.isHovered ? color.opacity(0.16) : .clear))
            }
            .overlay {
                if isEditing {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(color, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .clickable(hover)
        .overlay(RightClickArea {
            peek.close()
            ui.editing = group.folder
        })
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { record(geo.size.width) }
                .onChange(of: geo.size.width) { _, width in record(width) }
        })
        .help(group.isFolded ? "" : "Hide \(group.name)'s tabs. Right-click to edit the group")
        .accessibilityLabel("\(group.name) group, \(group.docs.count) \(group.docs.count == 1 ? "tab" : "tabs")")
        .accessibilityHint(group.isFolded ? "Shows its tabs" : "Hides its tabs")
        .popover(isPresented: Binding(get: { isEditing }, set: { if !$0 && isEditing { ui.editing = nil } }), arrowEdge: .bottom) {
            GroupEditor(session: session, folder: group.folder, ui: ui)
        }
        .background(Color.clear.popover(isPresented: Binding(get: { peek.isShown }, set: { if !$0 { peek.close() } }), arrowEdge: .bottom) {
            GroupPeek(session: session, docs: group.docs, peek: peek)
        })
        .onChange(of: hover.isHovered) { _, inside in
            peek.labelHovered = inside
            if inside, group.isFolded, !isEditing { peek.scheduleOpen() } else { peek.scheduleClose() }
        }
        .onChange(of: group.isFolded) { _, folded in if !folded { peek.close() } }
        .onChange(of: isEditing) { _, editing in if editing { peek.close() } }
    }

    private func record(_ width: CGFloat) {
        if ui.labelWidths[group.folder] != width { ui.labelWidths[group.folder] = width }
    }
}

/// Whether a folded group's hidden tabs are showing under its name. It opens after a short
/// hover and closes once the pointer has left both the name and the list.
@MainActor
final class PeekState: ObservableObject {
    @Published var isShown = false
    var labelHovered = false
    var popoverHovered = false
    private var pending: Task<Void, Never>?

    func scheduleOpen() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled, self.labelHovered else { return }
            self.isShown = true
        }
    }

    func scheduleClose() {
        pending?.cancel()
        guard isShown else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled, !self.labelHovered, !self.popoverHovered else { return }
            self.isShown = false
        }
    }

    func close() {
        pending?.cancel()
        popoverHovered = false
        if isShown { isShown = false }
    }
}

/// A folded group's hidden tabs; a click shows one (and unfolds the group).
private struct GroupPeek: View {
    @ObservedObject var session: SessionModel
    let docs: [OpenDocument]
    @ObservedObject var peek: PeekState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(docs) { doc in
                MenuRow {
                    peek.close()
                    session.focus(doc)
                } label: {
                    TabTypeIcon(ext: doc.url?.pathExtension.lowercased() ?? "md")
                    Text(session.tabTitle(for: doc))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Divider().padding(.vertical, 2)
            Text("Click the name to show its tabs")
                .font(.app(size: 12))
                .foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
        }
        .padding(6)
        .frame(width: 220)
        .onContinuousHover { phase in
            let inside = if case .active = phase { true } else { false }
            guard peek.popoverHovered != inside else { return }
            peek.popoverHovered = inside
            if !inside { peek.scheduleClose() }
        }
    }
}

/// Right-click (or control-click) on a group's name: rename it, pick its color, group it
/// with its parent folder or split it, fold or close it.
private struct GroupEditor: View {
    @ObservedObject var session: SessionModel
    let folder: URL
    @ObservedObject var ui: TabGroupUI
    @StateObject private var rename = RenameState()
    @FocusState private var nameFocused: Bool

    private var group: TabGroup? { session.tabGroups.first { $0.folder == folder } }

    var body: some View {
        let color = session.groupColor(folder)
        let count = group?.docs.count ?? 0
        let isFolded = session.foldedGroups.contains(folder)
        VStack(alignment: .leading, spacing: 2) {
            TextField("Group name", text: Binding(get: { rename.text ?? "" }, set: { rename.text = $0 }))
                .textFieldStyle(.plain)
                .font(.app(size: 13, weight: .medium))
                .foregroundStyle(Theme.foreground)
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.background))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(nameFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.border), lineWidth: 1)
                )
                .focused($nameFocused)
                .onSubmit {
                    commit()
                    ui.editing = nil
                }
                .onExitCommand {
                    rename.text = nil
                    ui.editing = nil
                }
                .onChange(of: nameFocused) { _, focused in if !focused { commit() } }
                .accessibilityLabel("Group name")
            if session.groupName(folder) == folder.namedAfter.prettyName {
                Text("Named after its folder")
                    .font(.app(size: 12))
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                    .padding(.bottom, 4)
            }
            HStack(spacing: 4) {
                ForEach(GroupColor.allCases, id: \.self) { option in
                    let isOn = option == color
                    Button { session.setGroupColor(folder, option) } label: {
                        Circle()
                            .fill(Theme.group(option))
                            .frame(width: 20, height: 20)
                            .padding(4)
                            .overlay(Circle().strokeBorder(isOn ? Theme.group(option) : .clear, lineWidth: 2))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .clickable()
                    .help(option.rawValue.capitalized)
                    .accessibilityLabel("\(option.rawValue.capitalized) group color")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            Divider().padding(.vertical, 2)
            if session.canLiftGroup(folder) {
                MenuRow {
                    ui.editing = nil
                    session.liftGroup(folder)
                } label: {
                    Text("Group with parent folder")
                }
                .help("One group for everything in \(folder.deletingLastPathComponent().lastPathComponent)")
            }
            if !session.splittableFolders(folder).isEmpty {
                MenuRow {
                    ui.editing = nil
                    session.splitGroup(folder)
                } label: {
                    Text("Split into subfolders")
                }
            }
            MenuRow {
                ui.editing = nil
                session.toggleFold(folder)
            } label: {
                Text(isFolded ? "Show tabs" : "Hide tabs")
            }
            MenuRow {
                ui.editing = nil
                session.closeGroup(folder)
            } label: {
                Text(count == 1 ? "Close 1 tab" : "Close \(count) tabs")
            }
        }
        .padding(6)
        .frame(width: 220)
        .onAppear {
            rename.text = session.groupName(folder)
            DispatchQueue.main.async { nameFocused = true }
        }
        .onDisappear(perform: commit)
    }

    /// An empty name, or the folder's own, gives the group its folder's name back (the model's rule).
    private func commit() {
        guard let text = rename.text, text != session.groupName(folder) else { return }
        session.renameGroup(folder, to: text)
    }
}

/// A plain, menu-like row in a group's popovers: 28 pt, muted on hover.
private struct MenuRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                label
                Spacer(minLength: 0)
            }
            .font(.app(size: 13))
            .foregroundStyle(Theme.foreground)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(hover.isHovered ? Theme.muted : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable(hover)
    }
}

/// Catches right-clicks (and control-clicks) inside its frame. SwiftUI has no right-click
/// without a menu, so a local event monitor takes them before they're dispatched; the view
/// itself never takes part in hit-testing, so clicks, drags and hover reach SwiftUI.
private struct RightClickArea: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.action = action
        return view
    }

    func updateNSView(_ nsView: CatcherView, context: Context) {
        nsView.action = action
    }

    final class CatcherView: NSView {
        var action: (() -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
                guard event.type == .rightMouseDown || event.modifierFlags.contains(.control) else { return event }
                let window = event.window
                let location = event.locationInWindow
                let caught = MainActor.assumeIsolated { () -> Bool in
                    guard let self, window === self.window, !self.isHiddenOrHasHiddenAncestor,
                          self.bounds.contains(self.convert(location, from: nil)) else { return false }
                    self.action?()
                    return true
                }
                return caught ? nil : event
            }
        }
    }
}
