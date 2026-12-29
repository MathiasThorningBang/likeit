import AppKit
import SwiftUI

/// A file or folder in the sidebar's tree.
struct FileNode: Identifiable, Equatable {
    let url: URL
    let children: [FileNode]? // nil for a file
    var id: URL { url }
    var name: String { url.lastPathComponent }
    var ext: String { url.pathExtension.lowercased() }
}

/// The tag a file type gets in tabs and the sidebar: what it is in the boards' words,
/// or a code file's format (CSS, JS, JSON). Nil for anything else.
enum FileKind {
    static let order = ["Canvas", "Page", "MD", "Code"]

    static func kind(_ ext: String) -> String? {
        switch ext {
        case "canvas": "Canvas"
        case "html", "htm": "Page"
        case _ where FolderScanner.markdownExtensions.contains(ext): "MD"
        case _ where FolderScanner.codeExtensions.contains(ext): "Code"
        default: nil
        }
    }

    static func label(_ ext: String) -> String? {
        kind(ext) == "Code" ? ext.uppercased() : kind(ext)?.uppercased()
    }
}

/// The tag itself: the type's color on a 12 % tint of it, as on the home tab's tiles.
struct FileTypeTag: View {
    let ext: String

    var body: some View {
        if let label = FileKind.label(ext) {
            Text(label)
                .font(.app(size: 12, weight: .semibold))
                .foregroundStyle(Theme.fileType(ext))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.fileType(ext).opacity(0.12)))
                .fixedSize()
        }
    }
}

/// The sidebar's folder, open folders and sort, for the document in front.
@MainActor
final class FileTreeModel: ObservableObject {
    @Published private(set) var root: URL?
    @Published private(set) var nodes: [FileNode] = []
    @Published var expanded: Set<URL> = []
    @Published var sortByKind = UserDefaults.standard.object(forKey: "filesSortByKind") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sortByKind, forKey: "filesSortByKind") }
    }
    private var refresh: Task<Void, Never>?

    /// The project's folder: the canvas's own, or for a page, note or code file the
    /// nearest folder up to three levels above it with a .canvas or a project marker
    /// (`projectMarkers`). Else the file's folder.
    nonisolated static func root(for file: URL) -> URL {
        let folder = file.deletingLastPathComponent()
        if FolderScanner.isCanvas(file) { return folder }
        var dir = folder
        for _ in 0..<4 {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            if items.contains(where: { $0.hasSuffix(".canvas") || projectMarkers.contains($0) }) { return dir }
            let up = dir.deletingLastPathComponent()
            if up.path == dir.path { break }
            dir = up
        }
        return folder
    }

    /// Files that make their folder a project, even without a board.
    nonisolated static let projectMarkers: Set<String> = ["AGENTS.md", "CLAUDE.md", ".git", "package.json"]

    /// Shows `root` (the file's group folder) with the file's folders open. Without
    /// a root, the file's own project folder.
    func show(_ file: URL?, root: URL?) {
        guard let file else { return }
        let root = root ?? Self.root(for: file)
        // The open file's folders, so it's in view. Canonical like the group folder.
        let folder = file.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        for dir in sequence(first: folder, next: { $0.path.count > root.path.count ? $0.deletingLastPathComponent() : nil })
        where dir.path.count > root.path.count {
            expanded.insert(dir)
        }
        guard root != self.root else { return }
        self.root = root
        nodes = FolderScanner.tree(root)
        // Agents add and remove files: look again every second and a half while shown.
        refresh?.cancel()
        // At utility too, or awaiting the scan raises it to the main actor's priority.
        refresh = Task(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let root = self?.root else { return }
                // A big folder takes far longer than a frame: scan it off the main actor.
                let fresh = await Task.detached(priority: .utility) { FolderScanner.tree(root) }.value
                // The sidebar may have closed or moved to another folder during the scan.
                guard !Task.isCancelled, let self, self.root == root else { return }
                if fresh != self.nodes { self.nodes = fresh }
            }
        }
    }

    func stop() {
        refresh?.cancel()
        refresh = nil
        root = nil
    }

    func toggle(_ folder: URL) {
        if expanded.contains(folder) { expanded.remove(folder) } else { expanded.insert(folder) }
    }

    /// The rows on screen, depth first, with open folders' contents under them.
    var rows: [(node: FileNode, depth: Int)] {
        var out: [(FileNode, Int)] = []
        func walk(_ nodes: [FileNode], _ depth: Int) {
            for node in sorted(nodes) {
                out.append((node, depth))
                if let children = node.children, expanded.contains(node.url) { walk(children, depth + 1) }
            }
        }
        walk(nodes, 0)
        return out
    }

    /// Kind: folders, then boards, pages, notes and code, each by name. Name: Finder's order.
    private func sorted(_ nodes: [FileNode]) -> [FileNode] {
        guard sortByKind else { return nodes }
        func rank(_ node: FileNode) -> Int {
            if node.children != nil { return -1 }
            return FileKind.kind(node.ext).flatMap { FileKind.order.firstIndex(of: $0) } ?? FileKind.order.count
        }
        return nodes.sorted { a, b in
            rank(a) != rank(b) ? rank(a) < rank(b) : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

/// The active tab's group folder, or all projects, on the left of every tab, like Figma's layers.
/// Hidden to a small icon in the editor's corner, as the canvas's Properties panel;
/// also from View > Hide Files (⌘\\), which doesn't animate (a shortcut shouldn't).
/// A click on a file that's on the open board shows its frame; anything else, or a
/// double-click, opens it in a tab.
struct FileSidebar: View {
    @ObservedObject var session: SessionModel
    @StateObject private var model = FileTreeModel()

    /// Default width; dragging the right edge sets it between `widths`, a double-click resets it.
    static let width: CGFloat = 240
    static let widths: ClosedRange<CGFloat> = 200...400
    @AppStorage("sidebarWidth") private var columnWidth: Double = Self.width

    /// A drawer's curve (ease-out, iOS-like) at 250 ms. Reduce Motion drops the slide
    /// and keeps a fade.
    static let motion = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.25)

    static func setShown(_ shown: Bool, in session: SessionModel) {
        withAnimation(motion) { session.showFiles = shown }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            switch session.sidebarLevel {
            case .projects:
                projects.transition(levelTransition(from: .leading))
            case .folder:
                folder.transition(levelTransition(from: .trailing))
            }
        }
        .frame(width: columnWidth, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .background(Theme.background)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }
        .overlay(alignment: .trailing) { resizeHandle }
        .onAppear(perform: showActive)
        .onDisappear { model.stop() }
        .onChange(of: session.activeDoc?.url) { showActive() }
        // Grouping with the parent folder, or splitting, moves the tab to another group.
        .onChange(of: session.activeDoc.flatMap { session.groupFolder(for: $0) }) { showActive() }
    }

    /// A strip over the right edge: drag to resize, double-click for the default width.
    private var resizeHandle: some View {
        let handle = Color.clear
            .frame(width: 8)
            .contentShape(Rectangle())
            .offset(x: 4)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    // The sidebar starts at the window's left edge, so the pointer's x is the width.
                    .onChanged { drag in
                        columnWidth = min(max(drag.location.x, Self.widths.lowerBound), Self.widths.upperBound)
                    }
            )
            .onTapGesture(count: 2) { columnWidth = Self.width }
        return Group {
            if #available(macOS 15, *) {
                handle.pointerStyle(.columnResize)
            } else {
                handle.onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
            }
        }
    }

    /// The active tab's group folder, the same folder its tab is grouped by.
    private func showActive() {
        model.show(session.activeDoc?.url, root: session.activeDoc.flatMap { session.groupFolder(for: $0) })
    }

    /// Going in, the folder comes from the right; going back, the projects from the left.
    private func levelTransition(from edge: Edge) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .offset(x: edge == .leading ? -24 : 24).combined(with: .opacity)
    }

    private func setLevel(_ level: SidebarLevel) {
        withAnimation(Self.motion) { session.sidebarLevel = level }
    }

    private func header<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 4, content: content)
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(height: 40)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    /// Every project with open tabs, in tab order.
    private var projects: some View {
        let current = session.activeDoc.flatMap { session.groupFolder(for: $0) }
        return VStack(spacing: 0) {
            header {
                Text("Projects")
                    .font(.app(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Spacer(minLength: 0)
                SidebarToggle(help: "Hide files") { FileSidebar.setShown(false, in: session) }
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(session.tabGroups) { group in
                        ProjectRow(group: group, isCurrent: group.folder == current) {
                            session.focusGroup(group.folder)
                            setLevel(.folder)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    /// The active tab's project folder.
    private var folder: some View {
        VStack(spacing: 0) {
            header {
                BackButton { setLevel(.projects) }
                Text(session.activeDoc.flatMap { session.group(for: $0)?.name } ?? model.root?.lastPathComponent ?? "Files")
                    .font(.app(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button(model.sortByKind ? "Kind" : "Name") { model.sortByKind.toggle() }
                    .buttonStyle(.plain)
                    .font(.app(size: 12))
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.horizontal, 8)
                    .help(model.sortByKind ? "Sorted by kind. Click to sort by name" : "Sorted by name. Click to sort by kind")
                SidebarToggle(help: "Hide files") { FileSidebar.setShown(false, in: session) }
            }

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.rows, id: \.node.id) { row in
                        let isCurrent = row.node.url.standardizedFileURL == session.activeDoc?.url?.standardizedFileURL
                        FileRow(node: row.node, depth: row.depth,
                                isOpen: model.expanded.contains(row.node.url),
                                isCurrent: isCurrent,
                                isOpenElsewhere: !isCurrent && row.node.children == nil && session.document(for: row.node.url) != nil,
                                click: { click(row.node) },
                                doubleClick: { if row.node.children == nil { AppModel.shared.open(row.node.url) } },
                                newGroup: row.node.children == nil ? nil : { session.makeGroup(row.node.url) })
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func click(_ node: FileNode) {
        if node.children != nil {
            model.toggle(node.url)
            return
        }
        guard node.url.standardizedFileURL != session.activeDoc?.url?.standardizedFileURL else { return }
        // On the board in front: show the frame there. Otherwise open it.
        if let doc = session.activeDoc, doc.isCanvas,
           let canvas = session.editorPool.controllers[doc.id] as? CanvasController {
            canvas.showFile(node.url) { shown in
                if !shown { AppModel.shared.open(node.url) }
            }
        } else {
            AppModel.shared.open(node.url)
        }
    }
}

private struct FileRow: View {
    let node: FileNode
    let depth: Int
    let isOpen: Bool
    let isCurrent: Bool
    let isOpenElsewhere: Bool
    let click: () -> Void
    let doubleClick: () -> Void
    /// Folders only: New Group from Folder.
    let newGroup: (() -> Void)?
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.app(size: 9, weight: .semibold))
                .foregroundStyle(Theme.mutedForeground)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .frame(width: 12)
                .opacity(node.children == nil ? 0 : 1)
            FileTypeTag(ext: node.children == nil ? node.ext : "")
            Text(FileKind.kind(node.ext) != nil && node.children == nil ? node.url.prettyName : node.name)
                .font(.app(size: 13, weight: isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? Theme.foreground : Theme.secondaryForeground)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if isOpenElsewhere {
                Circle().fill(Theme.mutedForeground).frame(width: 6, height: 6)
                    .help("Open in another tab")
            }
        }
        .padding(.leading, 6 + CGFloat(depth) * 14)
        .padding(.trailing, 8)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 6).fill(
            isCurrent ? ThemeSettings.shared.accent.opacity(0.14) : (hover.isHovered ? Theme.muted : .clear)))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .clickable(hover)
        .onTapGesture(perform: click)
        .simultaneousGesture(TapGesture(count: 2).onEnded(doubleClick))
        .help(node.url.path)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
            Button("Copy Path") { AppModel.shared.copyPath(node.url) }
            if let newGroup {
                Divider()
                Button("New Group from Folder", action: newGroup)
            }
        }
    }
}

/// A project on the sidebar's top level: its folder in the group's color, name, path
/// and open tabs. A click shows its folder.
private struct ProjectRow: View {
    let group: TabGroup
    let isCurrent: Bool
    let click: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        let color = Theme.group(group.color)
        HStack(alignment: .top, spacing: 8) {
            ZStack {
                Image(systemName: "folder.fill").foregroundStyle(color.opacity(0.22))
                Image(systemName: "folder").foregroundStyle(color)
            }
            .font(.app(size: 14))
            .frame(width: 16, height: 20)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(group.name)
                        .font(.app(size: 13, weight: .medium))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(group.docs.count) open")
                        .font(.app(size: 12).monospacedDigit())
                        .foregroundStyle(Theme.mutedForeground)
                        .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.app(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(width: 12)
                }
                .frame(height: 20)
                Text((group.folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    .font(.app(size: 12))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(height: 16, alignment: .leading)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(
            isCurrent ? Theme.muted : (hover.isHovered ? Theme.foreground.opacity(0.05) : .clear)))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .clickable(hover)
        .onTapGesture(perform: click)
        .help(group.folder.path)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([group.folder]) }
            Button("Copy Path") { AppModel.shared.copyPath(group.folder) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The header's way back from a project's folder to all projects.
private struct BackButton: View {
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.app(size: 12, weight: .semibold))
                .foregroundStyle(hover.isHovered ? Theme.foreground : Theme.mutedForeground)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover.isHovered ? Theme.muted : .clear))
        }
        .buttonStyle(.plain)
        .padding(.leading, -6)
        .clickable(hover)
        .help("All projects")
        .accessibilityLabel("All projects")
    }
}

/// The sidebar icon that hides or shows a side panel, as in Figma. Floating, it sits
/// over the editor with a border, like the canvas's #props-show.
struct SidebarToggle: View {
    let help: String
    var floating = false
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.app(size: 14))
                .foregroundStyle(hover.isHovered ? Theme.foreground : Theme.secondaryForeground)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(
                    floating ? Theme.background : (hover.isHovered ? Theme.muted : .clear)))
                .overlay {
                    if floating { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border) }
                }
        }
        .buttonStyle(.plain)
        .clickable(hover)
        .help(help)
        .accessibilityLabel(help)
    }
}
