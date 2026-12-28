import Foundation

/// A Next.js (App Router) project as a board: its static routes, the page file behind
/// each, and the dev server's port. Pages on the board are `link` nodes to localhost.
struct NextProject {
    struct Page {
        let route: String
        /// Relative to the project folder, e.g. "app/(marketing)/pricing/page.tsx".
        let file: String
    }

    let folder: URL
    let pages: [Page]
    /// Routes with a [segment]: they need a real value, so they aren't placed.
    let dynamicCount: Int
    let port: Int

    var origin: String { "http://localhost:\(port)" }

    /// Nil if the folder has no next.config.* or no app/ (or src/app/) directory.
    init?(_ folder: URL) {
        let fm = FileManager.default
        let configs = ["next.config.js", "next.config.mjs", "next.config.ts", "next.config.cjs"]
        guard configs.contains(where: { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }),
              let app = ["app", "src/app"].map({ folder.appendingPathComponent($0) })
                .first(where: { fm.fileExists(atPath: $0.path) })
        else { return nil }

        var pages: [Page] = []
        var dynamic = 0
        let files = fm.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in files where file.deletingPathExtension().lastPathComponent == "page"
            && ["tsx", "jsx", "ts", "js", "mdx"].contains(file.pathExtension) {
            let segments = file.deletingLastPathComponent().path
                .dropFirst(app.path.count).split(separator: "/").map(String.init)
            // _private folders, @parallel slots and (.)intercepting routes aren't routes of their own.
            if segments.contains(where: { $0.hasPrefix("_") || $0.hasPrefix("@") || $0.hasPrefix("(.") }) { continue }
            if segments.contains(where: { $0.hasPrefix("[") }) { dynamic += 1; continue }
            let route = "/" + segments.filter { !($0.hasPrefix("(") && $0.hasSuffix(")")) }.joined(separator: "/")
            let relative = String(file.path.dropFirst(folder.path.count + 1))
            pages.append(Page(route: route, file: relative))
        }
        self.folder = folder
        self.pages = pages.sorted { ($0.route == "/" ? "" : $0.route) < ($1.route == "/" ? "" : $1.route) }
        dynamicCount = dynamic
        port = Self.devPort(folder) ?? 3000
    }

    /// The page file for a URL on this project's dev server, if it's one of its routes.
    func file(for url: String) -> String? {
        guard let path = URL(string: url)?.path else { return nil }
        let route = path.isEmpty ? "/" : path
        return pages.first { $0.route == route }?.file
    }

    /// `next dev -p 3001` or `--port 3001` in package.json's dev script.
    private static func devPort(_ folder: URL) -> Int? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("package.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dev = (json["scripts"] as? [String: Any])?["dev"] as? String,
              let match = dev.firstMatch(of: #/(?:-p|--port)[ =](\d+)/#)
        else { return nil }
        return Int(match.1)
    }
}
