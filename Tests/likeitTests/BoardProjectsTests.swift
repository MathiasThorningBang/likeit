import Foundation
import Testing
@testable import likeit

/// What Home lists for a project.
struct BoardProjectsTests {
    @Test func everyMarkdownExtensionIsCountedAsMarkdown() {
        for ext in FolderScanner.markdownExtensions { #expect(FileKind.kind(ext) == "MD") }
    }
}
