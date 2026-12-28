import Foundation
import Testing
@testable import likeit

/// The word count under Contents. Text from the page is an NSString underneath, text from
/// disk isn't: both must count the same.
@MainActor struct StatsTests {
    @Test func textFromThePageCountsLikeTextFromDisk() {
        let text = "# Grød\n\n```js\nskjult kode\n```\nBlåbær og øl cafe\u{301} 👩‍👩‍👧 – ½\n"
        let fromPage = NSMutableString(string: text).copy() as! NSString as String
        #expect(!fromPage.isContiguousUTF8)
        #expect(OpenDocument.stats(for: fromPage) == OpenDocument.stats(for: text))
        // Not the code block, the #, the emoji or the dash.
        #expect(OpenDocument.stats(for: text).hasPrefix("6 words"))
    }
}
