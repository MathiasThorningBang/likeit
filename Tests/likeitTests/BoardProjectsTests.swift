import Foundation
import Testing
@testable import likeit

/// What Home lists for a project.
struct BoardProjectsTests {
    @Test func aBigSubfolderDoesNotHideTheBoard() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "likeit-projects-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? fm.removeItem(at: root) }
        let images = root.appending(path: "public")
        try fm.createDirectory(at: images, withIntermediateDirectories: true)
        for i in 0..<2100 { fm.createFile(atPath: images.appending(path: "\(i).png").path, contents: nil) }
        try #"{"nodes":[]}"#.write(to: root.appending(path: "design.canvas"), atomically: true, encoding: .utf8)
        let projects = BoardProjects.scan(folders: [root], recents: [])
        #expect(projects.first?.boards.map(\.lastPathComponent) == ["design.canvas"])
    }

    @Test func everyMarkdownExtensionIsCountedAsMarkdown() {
        for ext in FolderScanner.markdownExtensions { #expect(FileKind.kind(ext) == "MD") }
    }
}
