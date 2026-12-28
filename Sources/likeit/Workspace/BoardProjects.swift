import Foundation

/// A project on the home tab: the folder `FileTreeModel.root(for:)` gives for what was
/// opened, with its boards, what's in it per kind and when it was last used. A folder
/// without a board is a project too (a folder of notes).
struct BoardProject: Identifiable, Equatable {
    let folder: URL
    /// The folder's .canvas files, last used first.
    let boards: [URL]
    /// Files per FileKind ("Canvas", "Page", "MD", "Code"), not counting other
    /// projects' folders inside this one.
    let counts: [String: Int]
    /// Every file counted, for the search.
    let files: [URL]
    let lastUsed: Date?
    /// The project this one's folder sits in, if any.
    let parent: URL?
    /// The dev server's port, for a Next.js project.
    let nextPort: Int?
    /// The first board's frames, for the card's minimap, and its first page, for the cover.
    let map: BoardMap?

    var id: URL { folder }
    var name: String { folder.namedAfter.lastPathComponent }
}

/// A board's nodes as kinds and rects in canvas coordinates.
struct BoardMap: Equatable {
    enum Kind { case group, page, live, note, other }
    struct Node: Equatable {
        let kind: Kind
        let rect: CGRect
    }
    /// An .html frame: its file and the size of its node, which is what a picture of it needs.
    struct Page: Hashable {
        let board: URL
        let file: URL
        let width: Int
        let height: Int
    }
    let nodes: [Node]
    let bounds: CGRect
    /// The board's first page, for its card on Home: the .html frame nearest the top, then
    /// the left. Nil for a board without one (localhost frames, notes).
    let cover: Page?

    init?(_ url: URL) {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = json["nodes"] as? [[String: Any]] else { return nil }
        var pages: [(rect: CGRect, file: String)] = []
        let nodes = raw.compactMap { node -> Node? in
            let number = { (key: String) in (node[key] as? NSNumber)?.doubleValue }
            guard let x = number("x"), let y = number("y"), let w = number("width"), let h = number("height") else { return nil }
            let file = (node["file"] as? String ?? "").lowercased()
            let kind: Kind = switch node["type"] as? String {
            case "group": .group
            case "text": .note
            case "link": ((node["url"] as? String) ?? "").contains("localhost") || ((node["url"] as? String) ?? "").contains("127.0.0.1") ? .live : .other
            default: file.hasSuffix(".md") ? .note : (file.hasSuffix(".html") || file.hasSuffix(".htm")) ? .page : .other
            }
            let rect = CGRect(x: x, y: y, width: w, height: h)
            if kind == .page, node["type"] as? String == "file", let path = node["file"] as? String, w >= 1, h >= 1 {
                pages.append((rect, path))
            }
            return Node(kind: kind, rect: rect)
        }
        guard let first = nodes.first else { return nil }
        self.nodes = nodes
        bounds = nodes.dropFirst().reduce(first.rect) { $0.union($1.rect) }
        cover = pages.min { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }.map { page in
            // The same rule as the board (CanvasController.resolve): relative to its folder.
            let file = page.file.hasPrefix("/") ? URL(fileURLWithPath: page.file)
                : URL(fileURLWithPath: page.file, relativeTo: url.deletingLastPathComponent())
            return Page(board: url, file: file.standardizedFileURL,
                        width: Int(page.rect.width.rounded()), height: Int(page.rect.height.rounded()))
        }
    }
}

/// Home's file search: every project's files once, their names worked out when the
/// projects are scanned instead of on each keystroke.
struct FileSearch: Sendable {
    private struct Entry: Sendable {
        let url: URL
        let name, lowercased, fileName: String
        let length: Int
    }
    /// Shortest shown name first, so a search needs no sort of its own.
    private let entries: [Entry]

    init(_ projects: [BoardProject] = []) {
        // Standardizing a URL asks the disk: once per folder here, not once per file.
        var folders: [URL: URL] = [:]
        var seen: [URL: Set<[UInt8]>] = [:]
        entries = projects.flatMap(\.files)
            .filter { url in
                let parent = url.deletingLastPathComponent()
                let folder = folders[parent] ?? parent.standardizedFileURL
                folders[parent] = folder
                // Bytes: as strings, two spellings of an accented name would be one.
                return seen[folder, default: []].insert(Array(url.lastPathComponent.utf8)).inserted
            }
            .map { url in
                let name = url.prettyName
                return Entry(url: url, name: name, lowercased: name.lowercased(),
                             fileName: url.lastPathComponent, length: name.count)
            }
            .sorted { $0.length < $1.length }
    }

    /// At most 30: names that start with the query first, shortest first within each.
    func matches(_ query: String) -> [URL] {
        let prefix = query.lowercased()
        var starting: [URL] = [], containing: [URL] = []
        for entry in entries {
            // The shown name or the file's own: "design-sys" still finds "Design system".
            guard entry.name.localizedCaseInsensitiveContains(query) || entry.fileName.localizedCaseInsensitiveContains(query)
            else { continue }
            if entry.lowercased.hasPrefix(prefix) {
                starting.append(entry.url)
                if starting.count == 30 { break }
            } else if containing.count < 30 {
                containing.append(entry.url)
            }
        }
        return Array((starting + containing).prefix(30))
    }
}

enum BoardProjects {
    /// The projects behind the folders and recent files the session knows, newest first.
    static func scan(folders: [URL], recents: [RecentFile]) -> [BoardProject] {
        var roots: [URL] = []
        for url in folders.map({ $0.appendingPathComponent("_") }) + recents.map(\.url) {
            let root = FileTreeModel.root(for: url).standardizedFileURL
            if !roots.contains(root), FileManager.default.fileExists(atPath: root.path) { roots.append(root) }
        }
        let projects = roots.map { root in
            project(root, others: roots.filter { $0 != root }, recents: recents)
        }
        return projects.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
    }

    private static let skipped: Set<String> = ["node_modules", "build", "dist", ".next", "out", "assets"]

    private static func project(_ root: URL, others: [URL], recents: [RecentFile]) -> BoardProject {
        // Count what's in the folder, five levels down, stopping at other projects'
        // folders and at subfolders that are boards of their own.
        var counts: [String: Int] = [:]
        var files: [URL] = []
        var budget = 2000
        func walk(_ dir: URL, depth: Int) {
            let items = (try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
            // This folder's files before its subfolders: a big one would use up the budget
            // before the board beside it was reached.
            var folders: [URL] = []
            for url in items where budget > 0 {
                budget -= 1
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    let path = url.standardizedFileURL
                    guard depth < 5, !skipped.contains(url.lastPathComponent), !others.contains(path),
                          !hasBoard(url) else { continue }
                    folders.append(url)
                } else if let kind = FileKind.kind(url.pathExtension.lowercased()) {
                    counts[kind, default: 0] += 1
                    files.append(url)
                }
            }
            for folder in folders { walk(folder, depth: depth + 1) }
        }
        walk(root, depth: 1)

        let used = { (url: URL) in
            recents.first { $0.url.standardizedFileURL == url.standardizedFileURL }?.date
        }
        let inside = recents.filter { $0.url.path.hasPrefix(root.path + "/") }.map(\.date)
        // isCanvas first: standardizing a URL is slow, and only the boards need it.
        let boards = files.filter { FolderScanner.isCanvas($0) && $0.deletingLastPathComponent().standardizedFileURL == root }
            .sorted { (used($0) ?? .distantPast) > (used($1) ?? .distantPast) }
        let lastUsed = inside.max() ?? boards.compactMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.max()
        let parent = others.filter { root.path.hasPrefix($0.path + "/") }.max { $0.path.count < $1.path.count }
        return BoardProject(
            folder: root, boards: boards, counts: counts, files: files, lastUsed: lastUsed, parent: parent,
            nextPort: NextProject(root)?.port, map: boards.first.flatMap(BoardMap.init))
    }

    private static func hasBoard(_ dir: URL) -> Bool {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return items.contains { $0.hasSuffix(".canvas") }
    }

    /// Whether something answers on localhost:port (a running dev server).
    static func isRunning(port: Int) async -> Bool {
        guard let url = URL(string: "http://localhost:\(port)/") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 1)
        request.httpMethod = "HEAD"
        return (try? await URLSession.shared.data(for: request)) != nil
    }
}
