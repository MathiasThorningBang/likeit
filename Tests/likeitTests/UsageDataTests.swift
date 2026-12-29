import Foundation
import Testing
@testable import likeit

/// Usage data (#78): what an event may hold. TELEMETRY.md promises this list and no more.
struct UsageDataTests {
    @Test func aFileIsOneOfAFewKinds() {
        #expect(UsageData.FileKind(URL(fileURLWithPath: "/a/README.md")) == .markdown)
        #expect(UsageData.FileKind(URL(fileURLWithPath: "/a/Page.HTML")) == .html)
        #expect(UsageData.FileKind(URL(fileURLWithPath: "/a/acme.canvas")) == .board)
        #expect(UsageData.FileKind(URL(fileURLWithPath: "/a/logo.svg")) == .image)
        #expect(UsageData.FileKind(URL(fileURLWithPath: "/a/tokens.css")) == .code)
    }

    /// A rare extension could say what someone works on, so it's never sent.
    @Test func anUnknownExtensionIsOther() {
        #expect(UsageData.FileKind(URL(fileURLWithPath: "/a/pitch.acmeclient")) == .other)
        #expect(UsageData.FileKind(URL(fileURLWithPath: "/a/Makefile")) == .other)
    }

    @Test func aBoardsSizeIsARange() {
        #expect(UsageData.sizeRange(0) == "0")
        #expect(UsageData.sizeRange(10) == "1-10")
        #expect(UsageData.sizeRange(11) == "11-50")
        #expect(UsageData.sizeRange(50) == "11-50")
        #expect(UsageData.sizeRange(51) == "51-200")
        #expect(UsageData.sizeRange(200) == "51-200")
        #expect(UsageData.sizeRange(201) == "200+")
        #expect(UsageData.nodeCount(#"{"nodes":[{"id":"a"},{"id":"b"}],"edges":[{"id":"e"}]}"#) == 2)
        #expect(UsageData.nodeCount("not json") == 0)
    }

    /// The whole of what goes to PostHog for one event: these keys and nothing else.
    @Test func anEventHoldsOnlyWhatTheListSays() throws {
        let body = UsageData.payload(.fileOpened(.board), id: "install", key: "phc_test", app: "1.4", os: "15.2",
                                     date: Date(timeIntervalSince1970: 0))
        #expect(Set(body.keys) == ["api_key", "event", "distinct_id", "timestamp", "properties"])
        #expect(body["event"] as? String == "file_opened")
        #expect(body["distinct_id"] as? String == "install")
        let properties = try #require(body["properties"] as? [String: Any])
        #expect(Set(properties.keys) == ["kind", "app_version", "os_version", "$lib", "$geoip_disable", "$process_person_profile"])
        #expect(properties["kind"] as? String == "board")
        #expect(properties["$geoip_disable"] as? Bool == true)
        #expect(properties["$process_person_profile"] as? Bool == false)
    }

    @Test func eachEventHasItsOwnProperty() {
        #expect(UsageData.Event.appOpened.properties.isEmpty)
        #expect(UsageData.Event.fileEdited(.markdown).properties == ["kind": "markdown"])
        #expect(UsageData.Event.boardOpened(size: "11-50").properties == ["size": "11-50"])
        #expect(UsageData.Event.featureUsed(.liveFrames).properties == ["feature": "live_frames"])
        #expect(UsageData.Event.featureUsed(.annotation).name == "feature_used")
    }
}
