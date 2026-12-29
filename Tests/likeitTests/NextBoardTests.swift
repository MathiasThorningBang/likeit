import Foundation
import Testing
@testable import likeit

/// Board from Next.js Project writes into the user's board and reads their app folder.
struct NextBoardTests {
    private let folder = URL(fileURLWithPath: "/private/tmp/likeit-next-\(UUID().uuidString)")

    private func write(_ text: String, to path: String) throws {
        let file = folder.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    @Test func aBoardThatDoesNotParseIsNotAddedTo() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let board = folder.appending(path: "app.canvas")
        #expect((AppModel.canvasToAddTo(board)?["nodes"] as? [Any])?.isEmpty == true)
        try write("<<<<<<< HEAD\n{\"nodes\":[]}\n=======\n{}\n>>>>>>> main\n", to: "app.canvas")
        #expect(AppModel.canvasToAddTo(board) == nil)
        try write(#"{"nodes":[{"id":"a"}]}"#, to: "app.canvas")
        #expect((AppModel.canvasToAddTo(board)?["nodes"] as? [Any])?.count == 1)
    }

    @Test func interceptingRoutesArentPages() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write("", to: "next.config.js")
        for page in ["app/page.tsx", "app/feed/(.)new/page.tsx", "app/(..)(..)about/page.tsx", "app/(site)/pricing/page.tsx"] {
            try write("", to: page)
        }
        #expect(NextProject(folder)?.pages.map(\.route) == ["/", "/pricing"])
    }

    @Test func aProjectBehindASymlinkKeepsItsPagePaths() throws {
        let link = URL(fileURLWithPath: folder.path + "-link")
        defer { for url in [folder, link] { try? FileManager.default.removeItem(at: url) } }
        try write("", to: "next.config.js")
        try write("", to: "src/app/(site)/pricing/page.tsx")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        let page = NextProject(link)?.pages.first
        #expect(page?.route == "/pricing")
        #expect(page?.file == "src/app/(site)/pricing/page.tsx")
    }
}
