import Foundation
import Testing
@testable import likeit

/// An annotation's line hint, from the quote and the text around it.
@MainActor struct PassageLineTests {
    private let document = OpenDocument(url: URL(fileURLWithPath: "/tmp/notes.md"), text: """
    # Plan

    ## Monday
    - Call **the client**

    ## Friday
    - Call **the client**
    - Send the draft
    """)

    @Test func theTextAroundARepeatedPassageDecides() {
        #expect(document.line(of: "Call the client", prefix: "Monday\n", suffix: "\nFriday") == 4)
        #expect(document.line(of: "Call the client", prefix: "Friday\n", suffix: "\nSend the draft") == 7)
    }

    @Test func withoutContextTheFirstOneIsUsed() {
        #expect(document.line(of: "Call the client") == 4)
        #expect(document.line(of: "Not there") == nil)
    }
}
