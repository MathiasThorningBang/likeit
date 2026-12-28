import Foundation
import Testing
@testable import likeit

/// The dates name cached snapshots and Home covers, so they have to be bit for bit
/// the ones FileManager gave.
@MainActor struct ModificationDateTests {
    let manager = FileManager.default
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    init() throws {
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func attributesDate(_ url: URL) -> Date? {
        let path = url.resolvingSymlinksInPath().path
        return (try? manager.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// Many dates with their own nanoseconds: counting from 1970 only differs for some.
    func file(_ name: String, seconds: Int = 1_790_000_000, nanoseconds: Int = 123_456_789) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        var times = [timespec(tv_sec: seconds, tv_nsec: nanoseconds), timespec(tv_sec: seconds, tv_nsec: nanoseconds)]
        try #require(utimensat(AT_FDCWD, url.path, &times, 0) == 0)
        return url
    }

    func link(_ name: String, to destination: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try manager.createSymbolicLink(atPath: url.path, withDestinationPath: destination)
        return url
    }

    func expectSameDate(_ url: URL, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let expected = try #require(attributesDate(url), sourceLocation: sourceLocation)
        #expect(OpenDocument.modificationDate(url) == expected, sourceLocation: sourceLocation)
    }

    @Test func regularFiles() throws {
        defer { try? manager.removeItem(at: folder) }
        for index in 0..<100 {
            try expectSameDate(file("\(index).html", seconds: 1_790_000_000 + index * 7919,
                                    nanoseconds: index * 9_876_543))
        }
    }

    @Test func symlinkAndChain() throws {
        defer { try? manager.removeItem(at: folder) }
        let target = try file("real.html")
        let first = try link("first", to: "real.html")
        let second = try link("second", to: "first")
        let third = try link("third", to: second.path)
        for url in [first, second, third] {
            try expectSameDate(url)
            #expect(OpenDocument.modificationDate(url) == OpenDocument.modificationDate(target))
        }
    }

    @Test func danishName() throws {
        defer { try? manager.removeItem(at: folder) }
        try expectSameDate(file("æøå ÆØÅ.html"))
    }

    @Test func missingFile() {
        defer { try? manager.removeItem(at: folder) }
        let url = folder.appendingPathComponent("missing.html")
        #expect(attributesDate(url) == nil)
        #expect(OpenDocument.modificationDate(url) == nil)
    }

    /// Not nil: AnnotationsFile takes that for no file and would write over the link.
    @Test func danglingLinkHasItsOwnDate() throws {
        defer { try? manager.removeItem(at: folder) }
        try expectSameDate(link("annotations.json", to: "nowhere"))
    }
}
