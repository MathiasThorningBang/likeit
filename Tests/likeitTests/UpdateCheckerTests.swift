import Testing
@testable import likeit

/// The tag from latest.json ends up in a shell command in the user's clone.
struct UpdateCheckerTests {
    @Test func releaseTagsAreVersions() {
        #expect(UpdateChecker.isReleaseTag("v1.3"))
        #expect(UpdateChecker.isReleaseTag("v1.2.2"))
        #expect(UpdateChecker.isReleaseTag("v10"))
    }

    @Test func anythingElseIsNoTag() {
        for tag in ["", "1.3", "v", "v1.", "v1.3; rm -rf ~", "v1.3 && true", "v1.3\nmain", "main", "v1.3-beta", "$(id)", "$(id) v1", "--upload-pack=x"] {
            #expect(!UpdateChecker.isReleaseTag(tag), "\(tag)")
        }
    }
}
