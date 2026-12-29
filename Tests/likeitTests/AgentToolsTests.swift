import Foundation
import Testing
@testable import likeit

/// What the app may replace at ~/.local/bin/likeit.
struct AgentToolsTests {
    @Test func onlyALikeitLinkIsReplaced() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "likeit-link-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = folder.appending(path: "likeit")
        #expect(AgentTools.mayLink(at: link))
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "/gone/likeit.app/Templates/bin/likeit")
        #expect(AgentTools.mayLink(at: link))
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "/usr/bin/true")
        #expect(!AgentTools.mayLink(at: link))
        try fm.removeItem(at: link)
        try "#!/bin/sh\n".write(to: link, atomically: true, encoding: .utf8)
        #expect(!AgentTools.mayLink(at: link))
    }
}
