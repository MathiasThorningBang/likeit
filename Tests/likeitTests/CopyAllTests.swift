import Foundation
import Testing
@testable import likeit

/// Copy all (#47): one prompt for every open note in a folder's annotations.json.
@MainActor struct CopyAllTests {
    let file = URL(fileURLWithPath: "/p/.design/annotations.json")
    let entries: [[String: Any]] = [
        ["id": "m2", "n": 3, "status": "open", "file": "MOTION.md", "note": "Remove it",
         "anchor": ["quote": "Parallax, loops.", "line": 52]],
        ["id": "a1", "n": 1, "status": "open", "file": "AGENTS.md", "note": "Can go",
         "anchor": ["quote": "Body text at 16px"]],
        ["id": "s1", "n": 2, "status": "open", "frame": "screens/home.html", "file": "screens/home.html", "note": "Bigger",
         "element": ["dataId": "hero", "text": "Welcome"]],
        ["id": "n1", "n": 6, "status": "open", "frame": "http://localhost:3000/pricing", "route": "/pricing",
         "file": "app/pricing/page.tsx", "note": "Primary", "element": ["components": ["PricingPage", "Button"]]],
        ["id": "x", "n": 4, "status": "resolved", "file": "AGENTS.md", "note": "Done", "anchor": ["quote": "x"]],
        // Taken by the agent in watch mode (#17): not handed out again.
        ["id": "w", "n": 5, "status": "working", "file": "MOTION.md", "note": "Busy", "anchor": ["quote": "y"]],
    ]

    @Test func groupsOpenNotesByFileInTheirOwnForm() throws {
        let prompt = try #require(PreviewNotes.allPrompt(entries, file: file))
        #expect(prompt.count == 4)
        #expect(prompt.text.hasPrefix("Handle these annotations from /p/.design/annotations.json (id: a1, m2, n1, s1)."))
        #expect(prompt.text.hasSuffix("""
            1. AGENTS.md · "Body text at 16px"
               Can go
            3. MOTION.md:52 · "Parallax, loops."
               Remove it
            6. /pricing · app/pricing/page.tsx · PricingPage › Button
               Primary
            2. screens/home.html · [data-id="hero"] · "Welcome"
               Bigger
            """))
    }

    @Test func nothingOpenIsNothingToCopy() {
        #expect(PreviewNotes.allPrompt(entries.filter { $0["status"] as? String == "resolved" }, file: file) == nil)
    }

    @Test func othersCountsWhatAPanelDoesntShow() {
        let others = PreviewNotes.others(in: entries, shown: { $0["file"] as? String == "AGENTS.md" })
        #expect(others["count"] as? Int == 3)
        #expect(others["files"] as? [String] == ["MOTION.md", "screens/home.html", "app/pricing/page.tsx"])
    }
}
