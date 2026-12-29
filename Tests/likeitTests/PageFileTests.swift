import Foundation
import Testing
@testable import likeit

/// A note on a live frame names the page file behind its route, from the board's folder.
@MainActor struct PageFileTests {
    @Test func aBoardInTheLikeitFolderFindsTheProjectAbove() throws {
        // NextProject lists real paths, and the temporary directory is behind a symlink.
        let temp = realpath(NSTemporaryDirectory(), nil)!
        defer { free(temp) }
        let project = URL(fileURLWithPath: String(cString: temp)).appendingPathComponent(UUID().uuidString)
        for folder in ["app/pricing", "likeit"] {
            try FileManager.default.createDirectory(at: project.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try Data().write(to: project.appendingPathComponent("next.config.js"))
        try Data().write(to: project.appendingPathComponent("app/pricing/page.tsx"))
        let url = "http://localhost:3000/pricing"
        #expect(CanvasController.pageFile(for: url, from: project) == "app/pricing/page.tsx")
        #expect(CanvasController.pageFile(for: url, from: project.appendingPathComponent("likeit")) == "../app/pricing/page.tsx")
    }

    /// The open panel and Finder hand over URLs from NSURL, whose parent of "/" is "/..".
    @Test func theWalkUpEndsAtTheRoot() {
        for url in [URL(fileURLWithPath: "/tmp/site/likeit"), NSURL(fileURLWithPath: "/tmp/site/likeit") as URL] {
            // Capped, so that a walk without an end fails here instead of hanging.
            let folders = CanvasController.upFrom(url).prefix(10).map(\.path)
            #expect(folders == ["/tmp/site/likeit", "/tmp/site", "/tmp", "/"])
        }
    }
}
