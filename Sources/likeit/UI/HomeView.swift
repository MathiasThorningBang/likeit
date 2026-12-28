import AppKit
import SwiftUI

/// The home tab (likeit/screens/home/home-re-a-cover.html): search and the ways to open or
/// make something on top, then every board as a card with its first page as the cover, and
/// under them the folders without a board as a list. Both in the order they were last
/// opened. A click on a card opens its board, the last used one if the project has more.
struct HomeView: View {
    @ObservedObject var session: SessionModel
    /// One for the app: Home shows what it knew at once and scans again behind it.
    @ObservedObject private var model = HomeModel.shared
    @FocusState private var searchFocused: Bool

    var body: some View {
        Group {
            if model.loaded && model.projects.isEmpty && session.recents.isEmpty {
                EmptyHome()
            } else {
                ScrollView { page }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .background {
            // ⌘K: the search
            Button("") { searchFocused = true }
                .keyboardShortcut("k")
                .opacity(0)
        }
        .onAppear {
            model.query = ""
            refresh()
        }
        .onChange(of: session.projects.map(\.folderURL)) { refresh() }
        .onChange(of: session.recents.map(\.url)) { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            // Files added outside the app, like a new board.
            if (note.object as? NSWindow) === session.window { refresh() }
        }
    }

    private func refresh() {
        model.refresh(folders: session.projects.map(\.folderURL), recents: session.recents)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 28) {
            topBar
            if !model.loaded {
                // The first scan after launch: the page's shape while it runs.
                skeleton
            } else if model.query.isEmpty {
                sections(model.sortedProjects, sortable: true)
            } else {
                results
            }
        }
        .frame(maxWidth: 1160)
        .padding(.horizontal, 40)
        .padding(.top, 36)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            SearchField(query: $model.query, focused: $searchFocused)
                .frame(width: 380)
            Spacer(minLength: 16)
            HomeButton("Open…", icon: "folder", style: .ghost) { AppModel.shared.openPanel() }
            // Everything that makes something, named as in the File menu.
            HomeMenu {
                Button("New Board…") { AppModel.shared.newBoard() }
                Button("New File") { AppModel.shared.newDocument() }
                Button("Board from Next.js Project…") { AppModel.shared.newBoardFromProject() }
                Divider()
                // For the agent, in the project's folder: it sets likeit up there.
                Button("Copy Setup Prompt for Your Agent") { AppModel.shared.copy(EmptyHome.prompt, toast: "Prompt copied") }
            } label: {
                NewMenuLabel()
            }
        }
    }

    // MARK: Boards and folders

    /// Projects with a board as cards, the ones without as rows under them.
    @ViewBuilder
    private func sections(_ projects: [BoardProject], sortable: Bool) -> some View {
        let boards = projects.filter { !$0.boards.isEmpty }
        let folders = projects.filter(\.boards.isEmpty)
        if !boards.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionTitle("Boards")
                    Spacer()
                    if sortable { sortMenu }
                }
                // Four across at full width, fewer in a narrow window.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(boards) { project in
                        BoardCard(project: project, isOpen: isOpen(project),
                                  running: project.nextPort.map { model.running.contains($0) },
                                  lastUsed: project.lastUsed.map(HomeView.relative) ?? "")
                    }
                }
            }
        }
        if !folders.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle("Folders")
                    Spacer()
                    if sortable && boards.isEmpty { sortMenu }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 32), count: 2), spacing: 0) {
                    ForEach(Array(folders.enumerated()), id: \.element.id) { index, project in
                        FolderRow(project: project, isOpen: isOpen(project),
                                  lastUsed: project.lastUsed.map(HomeView.relative) ?? "", hasLine: index >= 2)
                    }
                }
            }
        }
    }

    /// The board cards as gray shapes, where they'll be.
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Boards")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(0..<4, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 0) {
                            Theme.muted.aspectRatio(1440.0 / 1024.0, contentMode: .fit)
                            Rectangle().fill(Theme.border).frame(height: 1)
                            VStack(alignment: .leading, spacing: 8) {
                                RoundedRectangle(cornerRadius: 4).fill(Theme.muted).frame(width: 110, height: 14)
                                RoundedRectangle(cornerRadius: 4).fill(Theme.muted).frame(width: 70, height: 10)
                            }
                            .padding(.horizontal, 14)
                            .padding(.top, 14)
                            .padding(.bottom, 14)
                        }
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var sortMenu: some View {
        HomeMenu {
            Button("Last opened") { model.sortByName = false }
            Button("Name") { model.sortByName = true }
        } label: {
            ChipLabel(model.sortByName ? "Name" : "Last opened", trailingIcon: "chevron.down")
        }
    }

    private func isOpen(_ project: BoardProject) -> Bool {
        session.openDocs.contains { $0.url?.path.hasPrefix(project.folder.path + "/") == true }
    }

    // MARK: Search

    @ViewBuilder
    private var results: some View {
        let projects = model.projects.filter { $0.name.localizedCaseInsensitiveContains(model.query) }
        let files = model.matchingFiles()
        if projects.isEmpty && files.isEmpty {
            Text("Nothing called “\(model.query)”")
                .font(.app(size: 16))
                .foregroundStyle(Theme.secondaryForeground)
        }
        if !files.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("Files")
                VStack(spacing: 2) {
                    ForEach(files, id: \.self) { url in
                        FileResultRow(url: url, project: model.projectName(for: url))
                    }
                }
            }
        }
        sections(projects, sortable: false)
    }

    static func relative(_ date: Date) -> String {
        let seconds = Date.now.timeIntervalSince(date)
        if seconds < 60 { return "Just now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if Calendar.current.isDateInToday(date) { return "\(Int(seconds / 3600)) h ago" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    static func baseName(_ url: URL) -> String {
        url.prettyName
    }

    /// The motion of the home tab: a strong ease-out, 200 ms.
    static let motion = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.2)
}

// MARK: - Model

/// The home tab's projects, scanned off the main thread, and its search and sort.
@MainActor
private final class HomeModel: ObservableObject {
    static let shared = HomeModel()

    @Published private(set) var projects: [BoardProject] = []
    @Published private(set) var loaded = false
    /// Ports where a dev server answered.
    @Published private(set) var running: Set<Int> = []
    @Published var query = ""
    @Published var sortByName = UserDefaults.standard.bool(forKey: "homeSortByName") {
        didSet { UserDefaults.standard.set(sortByName, forKey: "homeSortByName") }
    }
    private var scan: Task<Void, Never>?

    func refresh(folders: [URL], recents: [RecentFile]) {
        scan?.cancel()
        scan = Task { [weak self] in
            let projects = await Task.detached { BoardProjects.scan(folders: folders, recents: recents) }.value
            guard let self, !Task.isCancelled else { return }
            if projects != self.projects { self.projects = projects }
            loaded = true
            HomeCovers.shared.want(projects.compactMap { $0.map?.cover })
            var up: Set<Int> = []
            for port in Set(projects.compactMap(\.nextPort)) where await BoardProjects.isRunning(port: port) {
                up.insert(port)
            }
            // A cancelled check reads as "not running".
            if !Task.isCancelled, up != running { running = up }
        }
    }

    /// Last opened first, as scanned, or by name.
    var sortedProjects: [BoardProject] {
        guard sortByName else { return projects }
        return projects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Files whose name has the query, across every project, best match first.
    func matchingFiles() -> [URL] {
        var seen: Set<URL> = []
        let all = projects.flatMap(\.files).filter { seen.insert($0.standardizedFileURL).inserted }
        // The shown name or the file's own: "design-sys" still finds "Design system".
        let hits = all.filter { HomeView.baseName($0).localizedCaseInsensitiveContains(query) || $0.lastPathComponent.localizedCaseInsensitiveContains(query) }
        return Array(hits.sorted {
            let a = HomeView.baseName($0).lowercased().hasPrefix(query.lowercased())
            let b = HomeView.baseName($1).lowercased().hasPrefix(query.lowercased())
            return a != b ? a : HomeView.baseName($0).count < HomeView.baseName($1).count
        }.prefix(30))
    }

    /// The project a file belongs to: the deepest project folder above it.
    func projectName(for url: URL) -> String {
        projects.filter { url.path.hasPrefix($0.folder.path + "/") }
            .max { $0.folder.path.count < $1.folder.path.count }?.name
            ?? url.deletingLastPathComponent().lastPathComponent
    }
}

// MARK: - Cards and rows

/// What a project holds, as one line: "9 pages · 1 note". Code files are named only for a
/// folder without a board, or when there is nothing else to say.
@MainActor
private func contents(of project: BoardProject) -> String {
    let count = { (kind: String, one: String) -> String? in
        guard let n = project.counts[kind], n > 0 else { return nil }
        return "\(n) \(one)\(n == 1 ? "" : "s")"
    }
    var parts = [count("Page", "page"), count("MD", "note")].compactMap { $0 }
    if project.boards.isEmpty || parts.isEmpty, let code = count("Code", "code file") { parts.append(code) }
    if project.boards.count > 1 { parts.append("\(project.boards.count) boards") }
    if let parent = project.parent, parent.lastPathComponent != project.name { parts.append("in \(parent.lastPathComponent)") }
    return parts.joined(separator: " · ")
}

/// The last used board, or for a folder of notes its first file.
private func openTarget(of project: BoardProject) -> URL? { project.boards.first ?? project.files.first }

@MainActor
private func open(_ project: BoardProject) {
    if let target = openTarget(of: project) { AppModel.shared.open(target) } else {
        NSWorkspace.shared.activateFileViewerSelecting([project.folder])
    }
}

/// A card's or a row's menu: behind "…" and on a right-click.
private struct ProjectMenu: View {
    let project: BoardProject

    var body: some View {
        if project.boards.count > 1 {
            Section("Boards in \(project.name)") {
                ForEach(project.boards, id: \.self) { board in
                    Button(HomeView.baseName(board)) { AppModel.shared.open(board) }
                }
            }
        } else if let target = openTarget(of: project) {
            Button("Open \(HomeView.baseName(target))") { AppModel.shared.open(target) }
        }
        if !project.boards.isEmpty {
            Button("New Board in \(project.name)…") { AppModel.shared.newBoard(in: project.folder) }
        }
        Divider()
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([project.folder]) }
        Button("Copy Path") { AppModel.shared.copyPath(project.folder) }
        Divider()
        Button("Remove from Home") { AppModel.shared.session.removeFromHome(project.folder) }
    }
}

/// A project with a board: its first page as the cover, its name, when, and what's in it.
private struct BoardCard: View {
    let project: BoardProject
    let isOpen: Bool
    /// Nil when it isn't a Next.js project.
    let running: Bool?
    let lastUsed: String
    @StateObject private var hover = HoverState()
    @ObservedObject private var covers = HomeCovers.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            cover
            Rectangle().fill(Theme.border).frame(height: 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(project.name)
                        .font(.app(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    if isOpen { OpenDot() }
                    Spacer(minLength: 8)
                    Text(lastUsed)
                        .font(.app(size: 13))
                        .foregroundStyle(Theme.mutedForeground)
                        .fixedSize()
                }
                HStack(spacing: 8) {
                    Text(contents(of: project))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let running, let port = project.nextPort {
                        HStack(spacing: 6) {
                            Circle().fill(running ? Theme.fileType("css") : Theme.mutedForeground).frame(width: 6, height: 6)
                            Text(running ? "Running" : "Not running")
                        }
                        .foregroundStyle(running ? Theme.secondaryForeground : Theme.mutedForeground)
                        .fixedSize()
                        .help(running ? "The dev server answers on localhost:\(String(port))" : "The dev server isn't running")
                    }
                }
                .font(.app(size: 13))
                .foregroundStyle(Theme.mutedForeground)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
            hover.isHovered ? Theme.foreground.opacity(0.16) : Theme.border))
        .shadow(color: .black.opacity(hover.isHovered ? 0.06 : 0), radius: 8, y: 4)
        .offset(y: hover.isHovered && !reduceMotion ? -2 : 0)
        .animation(HomeView.motion, value: hover.isHovered)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .clickable(hover)
        .onTapGesture { open(project) }
        .contextMenu { ProjectMenu(project: project) }
        .help(project.folder.path)
    }

    /// The board's first page as a sheet on the gray ground (plain gray while its picture is
    /// made); the minimap for a board without an .html page or whose picture failed.
    private var cover: some View {
        Color.clear
            .aspectRatio(1440.0 / 1024.0, contentMode: .fit)
            .overlay {
                if let page = project.map?.cover, let cover = covers.covers[page] {
                    Sheet(cover: cover)
                } else if let map = project.map, map.cover == nil || covers.failed.contains(map.cover!) {
                    ZStack {
                        DotGrid()
                        Minimap(map: map)
                    }
                }
            }
            .background(Theme.muted)
            .clipped()
            .overlay(alignment: .topTrailing) {
                HomeMenu { ProjectMenu(project: project) } label: {
                    Image(systemName: "ellipsis")
                        .font(.app(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondaryForeground)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.background))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.border))
                }
                .padding(8)
                .opacity(hover.isHovered ? 1 : 0)
                .scaleEffect(hover.isHovered || reduceMotion ? 1 : 0.96)
            }
    }
}

/// A page on a card, like a sheet of paper on a table: 81 % of the card wide, with a soft
/// shadow. A page of one viewport lies whole in the middle; a longer one starts near the top
/// and runs off the bottom.
private struct Sheet: View {
    let cover: HomeCovers.Cover

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width * 0.81
            let size = cover.image.size
            let height = width * size.height / max(size.width, 1)
            Image(nsImage: cover.image)
                .resizable()
                .interpolation(.high)
                .frame(width: width, height: height)
                .overlay(Rectangle().strokeBorder(.black.opacity(0.06), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.1), radius: 9, y: 4)
                .frame(width: geometry.size.width, height: geometry.size.height,
                       alignment: cover.isLong ? .top : .center)
                .offset(y: cover.isLong ? geometry.size.width * 0.098 : 0)
        }
        .accessibilityHidden(true)
    }
}

/// A project without a board (a folder of notes or code): one row.
private struct FolderRow: View {
    let project: BoardProject
    let isOpen: Bool
    let lastUsed: String
    /// A line above: every row but the first of each column.
    let hasLine: Bool
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder")
                .font(.app(size: 13))
                .foregroundStyle(Theme.secondaryForeground)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.muted))
            Text(project.name)
                .font(.app(size: 14, weight: .medium))
                .foregroundStyle(Theme.foreground)
                .underline(hover.isHovered)
                .lineLimit(1)
                .layoutPriority(1)
            if isOpen { OpenDot() }
            // Where the folder sits; the name is before it.
            Text((project.folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 8)
            Text(contents(of: project))
                .lineLimit(1)
            Text(lastUsed)
                .lineLimit(1)
                .frame(width: 84, alignment: .trailing)
        }
        .font(.app(size: 13))
        .foregroundStyle(Theme.mutedForeground)
        .frame(height: 44)
        .overlay(alignment: .top) {
            if hasLine { Rectangle().fill(Theme.border).frame(height: 1) }
        }
        .contentShape(Rectangle())
        .clickable(hover)
        .onTapGesture { open(project) }
        .contextMenu { ProjectMenu(project: project) }
        .help(project.folder.path)
    }
}

/// A board's frames at their places, fitted to the card with a margin.
private struct Minimap: View {
    let map: BoardMap

    var body: some View {
        Canvas { context, size in
            let b = map.bounds
            guard b.width > 0, b.height > 0 else { return }
            let scale = min(size.width * 0.76 / b.width, size.height * 0.76 / b.height)
            let dx = (size.width - b.width * scale) / 2, dy = (size.height - b.height * scale) / 2
            for node in map.nodes {
                let r = CGRect(x: (node.rect.minX - b.minX) * scale + dx, y: (node.rect.minY - b.minY) * scale + dy,
                               width: max(node.rect.width * scale, 2), height: max(node.rect.height * scale, 2))
                let shape = Path(roundedRect: r, cornerRadius: 2)
                switch node.kind {
                case .group:
                    context.stroke(Path(roundedRect: r, cornerRadius: 4), with: .color(Theme.foreground.opacity(0.18)),
                                   style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                case .note:
                    context.fill(shape, with: .color(Theme.fileType("md").opacity(0.16)))
                case .page, .live, .other:
                    let edge = node.kind == .page ? Theme.fileType("html") : node.kind == .live ? Theme.fileType("css") : Theme.mutedForeground
                    context.fill(shape, with: .color(Theme.card))
                    context.stroke(shape, with: .color(edge.opacity(0.45)), lineWidth: 1)
                }
            }
        }
    }
}

/// The canvas's dot grid, behind minimaps and the empty Home's drawing.
private struct DotGrid: View {
    var body: some View {
        Canvas { context, size in
            let dot = Path(ellipseIn: CGRect(x: 0, y: 0, width: 1.6, height: 1.6))
            for x in stride(from: 5.0, to: size.width, by: 10) {
                for y in stride(from: 5.0, to: size.height, by: 10) {
                    context.fill(dot.offsetBy(dx: x, dy: y), with: .color(Theme.mutedForeground.opacity(0.35)))
                }
            }
        }
    }
}

// MARK: - Results

private struct FileResultRow: View {
    let url: URL
    let project: String
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 10) {
            FileTypeTag(ext: url.pathExtension.lowercased())
            Text(HomeView.baseName(url))
                .font(.app(size: 14, weight: .medium))
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
            Text(project)
                .font(.app(size: 13))
                .foregroundStyle(Theme.mutedForeground)
            Spacer(minLength: 16)
            Text((url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                .font(.app(size: 13))
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.head)
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 8).fill(hover.isHovered ? Theme.muted : .clear))
        .contentShape(Rectangle())
        .clickable(hover)
        .onTapGesture { AppModel.shared.open(url) }
    }
}

// MARK: - Empty

/// First launch: no projects yet. What likeit does, the ways in, an example board, and
/// a prompt for the agent (the "Første opstart" frames on likeit/likeit.canvas).
private struct EmptyHome: View {
    static let install = "likeit init"
    static let prompt = "/likeit-setup and design the first screen with me"

    var body: some View {
        VStack(spacing: 14) {
            art.padding(.bottom, 10)
            Text("Start with a board")
                .font(.app(size: 22, weight: .semibold))
                .foregroundStyle(Theme.foreground)
            Text("A board is a folder with a .canvas file. Pages, notes and tokens sit next to it, and your agents edit the same files.")
                .font(.app(size: 16))
                .foregroundStyle(Theme.secondaryForeground)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(width: 520)
            HStack(alignment: .top, spacing: 12) {
                CanCard(icon: "rectangle.3.group", title: "Every screen at once",
                        text: "Your pages live on one board, at every viewport.")
                CanCard(icon: "text.bubble", title: "Point, then ask",
                        text: "Press A, click an element and write what should change.")
                CanCard(icon: "dot.radiowaves.left.and.right", title: "No export",
                        text: "Your agent edits the files. The board updates as it saves.")
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 640)
            .padding(.vertical, 4)
            HStack(spacing: 8) {
                HomeButton("New board", icon: "plus", style: .primary) { AppModel.shared.newBoard() }
                HomeButton("Open folder…", icon: "folder", style: .bordered) { AppModel.shared.openPanel() }
                HomeButton("From Next.js project", icon: "n.circle", style: .bordered) { AppModel.shared.newBoardFromProject() }
            }
            HomeButton("Open an example board", icon: "rectangle.3.group", style: .ghost) { AppModel.shared.openExample() }
            Divider().frame(width: 640).overlay(Theme.border).padding(.top, 14)
            VStack(spacing: 8) {
                Text("Or ask your agent, in your project's folder")
                    .font(.app(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondaryForeground)
                HStack(spacing: 10) {
                    Text(Self.prompt)
                        .font(.app(size: 14))
                        .foregroundStyle(Theme.foreground)
                        .textSelection(.enabled)
                    HomeButton("Copy", style: .bordered) { AppModel.shared.copy(Self.prompt, toast: "Copied") }
                }
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .padding(.vertical, 8)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border))
                // The app installed the skills and the command at launch (AgentTools).
                (Text("Works in Claude Code, Codex, Cursor, OpenCode and Gemini CLI. In a terminal: ")
                 + Text(Self.install).font(.appMono(size: 12, weight: .medium)))
                    .font(.app(size: 13))
                    .foregroundStyle(Theme.mutedForeground)
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A board drawn in dashed outlines: a note and a group of three pages.
    private var art: some View {
        ZStack {
            DotGrid()
            Canvas { context, size in
                let frames: [(CGRect, Color)] = [
                    (CGRect(x: 0.06, y: 0.18, width: 0.16, height: 0.30), Theme.fileType("md")),
                    (CGRect(x: 0.28, y: 0.10, width: 0.66, height: 0.80), Theme.foreground.opacity(0.5)),
                    (CGRect(x: 0.32, y: 0.22, width: 0.17, height: 0.62), Theme.fileType("html")),
                    (CGRect(x: 0.53, y: 0.22, width: 0.17, height: 0.40), Theme.fileType("html")),
                    (CGRect(x: 0.74, y: 0.22, width: 0.17, height: 0.40), Theme.fileType("html")),
                ]
                for (unit, color) in frames {
                    let r = CGRect(x: unit.minX * size.width, y: unit.minY * size.height,
                                   width: unit.width * size.width, height: unit.height * size.height)
                    context.stroke(Path(roundedRect: r, cornerRadius: 6), with: .color(color.opacity(0.55)),
                                   style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
        }
        .frame(width: 360, height: 190)
        .background(Theme.muted)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }
}

// MARK: - Controls

/// One thing likeit does, on the empty Home.
private struct CanCard: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .font(.app(size: 15))
                .foregroundStyle(ThemeSettings.shared.accent)
                .frame(height: 18, alignment: .leading)
                .padding(.bottom, 4)
            Text(title)
                .font(.app(size: 14, weight: .semibold))
                .foregroundStyle(Theme.foreground)
            Text(text)
                .font(.app(size: 13))
                .foregroundStyle(Theme.secondaryForeground)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.border))
    }
}

/// The home tab's buttons, in the app's own colors instead of macOS's bordered style.
private struct HomeButton: View {
    enum Style { case primary, bordered, ghost }
    let title: String
    var icon: String?
    let style: Style
    let action: () -> Void
    @StateObject private var hover = HoverState()

    init(_ title: String, icon: String? = nil, style: Style, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.style = style
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon).font(.app(size: 13, weight: .medium)) }
                Text(title)
            }
            .font(.app(size: 14, weight: .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(background))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(style == .bordered ? Theme.border : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(PressStyle())
        .clickable(hover)
    }

    private var foreground: Color {
        switch style {
        case .primary: Color(hex: Brand.onAccentHex)
        case .bordered: Theme.foreground
        case .ghost: hover.isHovered ? Theme.foreground : Theme.secondaryForeground
        }
    }

    private var background: Color {
        switch style {
        case .primary: ThemeSettings.shared.accent.opacity(hover.isHovered ? 0.88 : 1)
        case .bordered: hover.isHovered ? Theme.muted : Theme.background
        case .ghost: hover.isHovered ? Theme.muted : .clear
        }
    }
}

/// The New menu's label: the primary button, with an arrow for the menu.
private struct NewMenuLabel: View {
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "plus").font(.app(size: 13, weight: .medium))
            Text("New")
            Image(systemName: "chevron.down").font(.app(size: 10, weight: .semibold))
        }
        .font(.app(size: 14, weight: .medium))
        .foregroundStyle(Color(hex: Brand.onAccentHex))
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 8).fill(ThemeSettings.shared.accent.opacity(hover.isHovered ? 0.88 : 1)))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .clickable(hover)
    }
}

/// Press feedback: a slight shrink on mouse down, as in the design (100 ms).
private struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct SearchField: View {
    @Binding var query: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.app(size: 13))
                .foregroundStyle(Theme.mutedForeground)
            TextField("Search files and projects", text: $query)
                .textFieldStyle(.plain)
                .font(.app(size: 14))
                .focused(focused)
                .onExitCommand { query = ""; focused.wrappedValue = false }
            if query.isEmpty {
                Kbd("⌘K")
            } else {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.mutedForeground)
                }
                .buttonStyle(.plain)
                .clickable()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
    }
}

private struct ChipLabel: View {
    let title: String
    var count: Int?
    var isOn = false
    var trailingIcon: String?
    @StateObject private var hover = HoverState()

    init(_ title: String, count: Int? = nil, isOn: Bool = false, trailingIcon: String? = nil) {
        self.title = title
        self.count = count
        self.isOn = isOn
        self.trailingIcon = trailingIcon
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.app(size: 14, weight: isOn ? .medium : .regular))
                .foregroundStyle(isOn || hover.isHovered ? Theme.foreground : Theme.secondaryForeground)
            if let count {
                Text("\(count)").font(.app(size: 12)).foregroundStyle(Theme.mutedForeground)
            }
            if let trailingIcon {
                Image(systemName: trailingIcon)
                    .font(.app(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.secondaryForeground)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 7).fill(isOn ? Theme.muted : .clear))
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .clickable(hover)
    }
}

/// A menu behind our own label: no pop-up button chrome, no arrow.
private struct HomeMenu<Items: View, Label: View>: View {
    @ViewBuilder let items: () -> Items
    @ViewBuilder let label: () -> Label

    var body: some View {
        Menu(content: items, label: label)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .clickable()
    }
}

private struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.app(size: 16, weight: .semibold))
            .foregroundStyle(Theme.foreground)
    }
}

private struct Kbd: View {
    let keys: String
    init(_ keys: String) { self.keys = keys }

    var body: some View {
        Text(keys)
            .font(.app(size: 12, weight: .medium))
            .foregroundStyle(Theme.mutedForeground)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 5).fill(Theme.background))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.border))
    }
}

/// The file or project is open in a tab.
private struct OpenDot: View {
    var body: some View {
        Circle()
            .fill(Theme.mutedForeground)
            .frame(width: 6, height: 6)
            .accessibilityLabel("Open in a tab")
    }
}
