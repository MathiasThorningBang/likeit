import Foundation
import Testing
@testable import likeit

/// Home's search works from names prepared once per scan. It must give what searching and
/// sorting the files themselves gives, in the same order.
@MainActor struct FileSearchTests {
    static func project(_ folder: String, _ files: [String]) -> BoardProject {
        let root = URL(fileURLWithPath: folder)
        return BoardProject(folder: root, boards: [], counts: [:], files: files.map { root.appendingPathComponent($0) },
                            lastUsed: nil, parent: nil, nextPort: nil, map: nil)
    }

    /// The search as it was, on every keystroke.
    static func reference(_ projects: [BoardProject], _ query: String) -> [URL] {
        var seen: Set<URL> = []
        let all = projects.flatMap(\.files).filter { seen.insert($0.standardizedFileURL).inserted }
        let hits = all.filter { HomeView.baseName($0).localizedCaseInsensitiveContains(query) || $0.lastPathComponent.localizedCaseInsensitiveContains(query) }
        return Array(hits.sorted {
            let a = HomeView.baseName($0).lowercased().hasPrefix(query.lowercased())
            let b = HomeView.baseName($1).lowercased().hasPrefix(query.lowercased())
            return a != b ? a : HomeView.baseName($0).count < HomeView.baseName($1).count
        }.prefix(30))
    }

    static let words = [
        "a", "b", "A", "design", "Design", "system", "side", "æble", "Æble", "ørred", "Ålborg", "a\u{30A}",
        "caf\u{E9}", "cafe\u{301}", "CAFÉ", "cafe", "straße", "STRASSE", "ss", "ẞ", "İstanbul", "istanbul",
        "ısıtma", "IŞIK", "i\u{307}", "🚀", "👨‍👩‍👧", "🇩🇰", "—", "–", "_", " ", "-", "ﬁl", "Σ", "ς", "12",
    ]

    @Test func matchesLikeSearchingTheFilesThemselves() {
        var seed: UInt64 = 7
        func random(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        func word() -> String { Self.words[random(Self.words.count)] }
        for size in [0, 1, 29, 31, 400] {
            let projects = (0..<4).map { folder in
                Self.project("/tmp/p\(folder % 3)", (0..<size / 4 + 1).map { _ in
                    (0...random(2)).map { _ in word() }.joined(separator: ["-", " ", ""][random(3)])
                        + [".md", ".html", ".canvas", ""][random(4)]
                })
            }
            let search = FileSearch(projects)
            var queries = ["", "a", "-", " ", ".", ".md", "md", "design-sys", "design sys", "zzz", "p1"] + Self.words
            queries += Self.words.map { $0.uppercased() } + (0..<100).map { _ in word() + word() }
            for query in queries {
                #expect(search.matches(query) == Self.reference(projects, query), "size \(size), query \(query)")
            }
        }
    }

    @Test func aFileInTwoProjectsShowsOnce() {
        let projects = [Self.project("/tmp/p", ["sub/note.md"]), Self.project("/tmp/p/sub", ["note.md"])]
        #expect(FileSearch(projects).matches("note") == Self.reference(projects, "note"))
        #expect(FileSearch(projects).matches("note").count == 1)
    }

    /// One folder by several spellings, as real files: the same file is listed once.
    @Test func oneFileByTwoPathsShowsOnce() throws {
        let name = "likeit-search-\(UUID().uuidString)"
        let folder = URL(fileURLWithPath: "/private/tmp/\(name)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub"), withIntermediateDirectories: true)
        for file in ["note.md", "caf\u{E9}.md", "sub/note.md"] { try Data().write(to: folder.appendingPathComponent(file)) }
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link.md"),
                                                   withDestinationURL: folder.appendingPathComponent("note.md"))
        let files = ["note.md", "caf\u{E9}.md", "sub/note.md", "link.md"]
        let projects = ["/private/tmp/\(name)", "/tmp/\(name)", "/tmp/\(name)/sub/.."].map { Self.project($0, files) }
            + [Self.project("/tmp/\(name)/sub", ["note.md", "../note.md"])]
        for query in ["note", "caf", "link", "md"] {
            #expect(FileSearch(projects).matches(query) == Self.reference(projects, query), "\(query)")
        }
    }
}
