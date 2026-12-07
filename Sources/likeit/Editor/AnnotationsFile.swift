import Foundation

/// A folder's .design/annotations.json, which the board, pages, markdown and the agent
/// (`likeit working`/`resolve`) all write. Every change is a fresh read, one entry changed
/// by id and an atomic write, so another writer's change a moment before stays.
@MainActor
final class AnnotationsFile {
    enum Failure: Error {
        case unreadable, locked, invalid, unwritable

        var message: String {
            switch self {
            case .unreadable: "Couldn't read the annotations"
            case .locked: "Your agent is working on this note"
            case .invalid, .unwritable: "Couldn't save the annotation"
            }
        }
    }

    let url: URL
    private var date: Date?
    /// The entries as last read or written, shown while the file doesn't parse.
    private var lastGood: [[String: Any]] = []

    init(folder: URL) {
        url = folder.appendingPathComponent(".design/annotations.json")
    }

    /// True once per change to the file, by the agent or another view.
    func changedOnDisk() -> Bool {
        OpenDocument.modificationDate(url) != date
    }

    /// Every entry, to show. While the file doesn't parse, the last list that did.
    func read() -> [[String: Any]] {
        (try? load()) ?? lastGood
    }

    /// No file is no notes; a file that doesn't parse (an agent halfway through writing
    /// it) is an error, never an empty list to write back. Read once per change either way:
    /// the write that mends it gives the file a new date.
    private func load() throws(Failure) -> [[String: Any]] {
        date = OpenDocument.modificationDate(url)
        guard date != nil else {
            lastGood = []
            return []
        }
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw .unreadable }
        lastGood = (json["annotations"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        return lastGood
    }

    /// add, edit, resolve, reopen or delete, and the file's entries after. `build` gives a
    /// new note's place (frame and element, or anchor) from what the page sent, or nil.
    @discardableResult
    func apply(_ body: [String: Any], build: ([String: Any]) -> [String: Any]?) throws(Failure) -> [[String: Any]] {
        var list = try load()
        let id = body["id"] as? String
        let index = list.firstIndex { $0["id"] as? String == id }
        switch body["action"] as? String {
        case "add":
            guard let input = body["annotation"] as? [String: Any],
                  let note = (input["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty,
                  var entry = build(input) else { throw .invalid }
            // The board names its new note, so the pin it drew keeps it. Without a name,
            // or with one that's taken, it gets one here.
            entry["id"] = id != nil && index == nil ? id : Self.newID()
            entry["n"] = (list.compactMap { $0["n"] as? Int }.max() ?? 0) + 1
            entry["status"] = "open"
            entry["note"] = note
            entry["created"] = ISO8601DateFormatter().string(from: Date())
            list.append(entry)
        case "resolve", "reopen":
            guard let index else { throw .invalid }
            if body["action"] as? String == "resolve" {
                list[index]["status"] = "resolved"
                list[index]["resolvedBy"] = "you"
            } else {
                list[index]["status"] = "open"
                list[index]["resolvedBy"] = nil
            }
        case "edit":
            // The new text isn't handled yet, so a note the agent resolved meanwhile opens again.
            // One it's working on can't change under it.
            guard let index,
                  let note = (body["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty
            else { throw .invalid }
            guard list[index]["status"] as? String != "working" else { throw .locked }
            list[index]["note"] = note
            list[index]["edited"] = ISO8601DateFormatter().string(from: Date())
            list[index]["status"] = "open"
            list[index]["resolvedBy"] = nil
        case "delete":
            list.removeAll { $0["id"] as? String == id }
        default:
            throw .invalid
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["annotations": list],
                                                     options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { throw .invalid }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: url, options: .atomic)) != nil else { throw .unwritable }
        date = OpenDocument.modificationDate(url)
        lastGood = list
        if body["action"] as? String == "add" { UsageData.shared.count(.featureUsed(.annotation)) }
        return list
    }

    static func newID() -> String {
        "a" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
    }

    /// Open and not yet taken by the agent: what Copy hands out.
    static func isOpen(_ entry: [String: Any]) -> Bool {
        !["resolved", "working"].contains(entry["status"] as? String)
    }
}
