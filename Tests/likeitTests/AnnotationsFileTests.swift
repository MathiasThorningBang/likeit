import Foundation
import Testing
@testable import likeit

/// Watch mode (#17): the board, pages, markdown and the agent all write annotations.json,
/// one entry at a time on a fresh read.
@MainActor struct AnnotationsFileTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    func file(_ entries: [[String: Any]]? = nil) throws -> AnnotationsFile {
        let file = AnnotationsFile(folder: folder)
        if let entries {
            try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: ["annotations": entries]).write(to: file.url)
        }
        return file
    }

    /// What another writer (the agent's CLI) puts in the file.
    func write(_ entries: [[String: Any]], to file: AnnotationsFile) throws {
        try JSONSerialization.data(withJSONObject: ["annotations": entries]).write(to: file.url)
    }

    let element: [String: Any] = ["selector": "h1", "point": [10, 20]]
    let place = { (input: [String: Any]) -> [String: Any]? in ["frame": "home.html", "element": input["element"]!] }

    @Test func noFileIsNoNotes() throws {
        #expect(try file().read().isEmpty)
    }

    @Test func addKeepsTheBoardsIdAndNumbersAcrossTheWholeFile() throws {
        let file = try file([["id": "m1", "n": 4, "status": "open", "note": "On a .md", "anchor": ["quote": "x"]]])
        let list = try file.apply(["action": "add", "id": "aboard", "annotation": ["note": " Bigger ", "element": element]], build: place)
        let added = try #require(list.last)
        #expect(added["id"] as? String == "aboard")
        #expect(added["n"] as? Int == 5)
        #expect(added["note"] as? String == "Bigger")
        #expect(added["status"] as? String == "open")
        #expect(added["frame"] as? String == "home.html")
    }

    @Test func aChangeKeepsWhatAnotherWriterDidJustBefore() throws {
        let file = try file([["id": "a", "n": 1, "status": "open", "note": "One"], ["id": "b", "n": 2, "status": "open", "note": "Two"]])
        _ = file.read()
        try write([["id": "a", "n": 1, "status": "resolved", "resolvedBy": "agent", "reply": "Done", "note": "One"],
                   ["id": "b", "n": 2, "status": "open", "note": "Two"]], to: file)
        let list = try file.apply(["action": "delete", "id": "b"], build: place)
        #expect(list.count == 1)
        #expect(list[0]["reply"] as? String == "Done")
    }

    @Test func aNoteTheAgentIsWorkingOnCantBeEdited() throws {
        let file = try file([["id": "a", "n": 1, "status": "working", "note": "One"]])
        #expect(throws: AnnotationsFile.Failure.locked) {
            try file.apply(["action": "edit", "id": "a", "note": "Changed"], build: place)
        }
        let reopened = try file.apply(["action": "reopen", "id": "a"], build: place)
        #expect(reopened[0]["status"] as? String == "open")
    }

    @Test func anUnreadableFileIsNeverWrittenOverAndShowsTheLastGoodList() throws {
        let file = try file([["id": "a", "n": 1, "status": "open", "note": "One"]])
        #expect(file.read().count == 1)
        try Data("{\"annotations\": [{\"id\": ".utf8).write(to: file.url)
        #expect(throws: AnnotationsFile.Failure.unreadable) {
            try file.apply(["action": "add", "annotation": ["note": "New", "element": element]], build: place)
        }
        #expect(try String(contentsOf: file.url, encoding: .utf8) == "{\"annotations\": [{\"id\": ")
        #expect(file.read().count == 1)
        // Read once: the board isn't sent the same list every second.
        #expect(!file.changedOnDisk())
    }

    @Test func theFirstNoteOfABoardMakesTheFile() throws {
        #expect(try file().apply(["action": "add", "annotation": ["note": "New", "element": element]], build: place).count == 1)
    }
}
