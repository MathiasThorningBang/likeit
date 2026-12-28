import Foundation

/// Usage data (#78): how likeit is used, counted through PostHog, and only after the user
/// has said yes. Everything the app sends about its use is in this file, and every event
/// and property is listed in TELEMETRY.md. Keep the two in step.
///
/// Never in an event: file, folder or project names, anything in a file, anything about
/// the user's agent (prompts, usage, skills, MCP), a name, an email or an account.
@MainActor
final class UsageData: ObservableObject {
    static let shared = UsageData()

    /// The PostHog project's key. It can only write events, so it's fine in the source.
    /// Empty: nothing is sent, whatever the user chose.
    nonisolated static let projectKey = "phc_oBF3yRNHKvMd3DKn5PGnRuUisccEQLAHrGYNS6CCTdhe"
    /// PostHog's EU cloud. The project is set to discard IP addresses.
    nonisolated static let endpoint = URL(string: "https://eu.i.posthog.com/i/v0/e/")!
    nonisolated static let posthog = URL(string: "https://posthog.com")!
    /// The full list for people: the privacy page.
    nonisolated static let list = URL(string: "https://www.likeit.website/privacy#usage-data")!

    private static let choiceKey = "usageDataChoice"
    private static let idKey = "usageDataInstallID"

    /// nil until the user has answered the question.
    @Published private(set) var isOn: Bool?
    /// Whether likeit was in use here before it asked: the question then says it's new.
    let wasInUse: Bool

    /// Files counted as edited since launch: one `file_edited` each. Never sent.
    private var edited: Set<URL> = []
    private let session = URLSession(configuration: .ephemeral)

    private init() {
        let defaults = UserDefaults.standard
        isOn = defaults.object(forKey: Self.choiceKey) as? Bool
        wasInUse = !(defaults.stringArray(forKey: "projectFolders") ?? []).isEmpty
    }

    /// At launch: one `app_opened`, when the answer is yes.
    func start() {
        count(.appOpened)
    }

    /// The user's answer, from the question or from Settings. Yes makes the install's
    /// random id; no removes it, so a later yes starts a new one.
    func set(_ on: Bool) {
        guard isOn != on else { return }
        isOn = on
        let defaults = UserDefaults.standard
        defaults.set(on, forKey: Self.choiceKey)
        if on {
            defaults.set(UUID().uuidString, forKey: Self.idKey)
            count(.appOpened)
        } else {
            defaults.removeObject(forKey: Self.idKey)
        }
    }

    // MARK: - What is counted

    /// A file's type as one of a fixed few. Never the extension itself: a rare one could
    /// say what someone works on.
    enum FileKind: String {
        case markdown, html, board, image, code, other

        init(_ url: URL) {
            let ext = url.pathExtension.lowercased()
            self = if FolderScanner.markdownExtensions.contains(ext) { .markdown }
                else if FolderScanner.htmlExtensions.contains(ext) { .html }
                else if FolderScanner.canvasExtensions.contains(ext) { .board }
                else if FolderScanner.imageExtensions.contains(ext) { .image }
                else if FolderScanner.codeExtensions.contains(ext) { .code }
                else { .other }
        }
    }

    /// The parts of likeit whose use is counted.
    enum Feature: String {
        case annotation
        case liveFrames = "live_frames"
    }

    enum Event: Equatable {
        case appOpened
        case fileOpened(FileKind)
        case fileEdited(FileKind)
        /// The number of nodes on the board, as a range.
        case boardOpened(size: String)
        case featureUsed(Feature)

        var name: String {
            switch self {
            case .appOpened: "app_opened"
            case .fileOpened: "file_opened"
            case .fileEdited: "file_edited"
            case .boardOpened: "board_opened"
            case .featureUsed: "feature_used"
            }
        }

        var properties: [String: String] {
            switch self {
            case .appOpened: [:]
            case .fileOpened(let kind), .fileEdited(let kind): ["kind": kind.rawValue]
            case .boardOpened(let size): ["size": size]
            case .featureUsed(let feature): ["feature": feature.rawValue]
            }
        }
    }

    /// A file opened in a tab: its kind, and for a board its size and whether it has live frames.
    func opened(_ url: URL, text: String) {
        guard isOn == true else { return }
        let kind = FileKind(url)
        count(.fileOpened(kind))
        guard kind == .board else { return }
        count(.boardOpened(size: Self.sizeRange(Self.nodeCount(text))))
        if text.contains("\"http://localhost:") || text.contains("\"http://127.0.0.1:") {
            count(.featureUsed(.liveFrames))
        }
    }

    /// A file saved from the app: once per file per launch.
    func saved(_ url: URL) {
        guard isOn == true, edited.insert(url.standardizedFileURL).inserted else { return }
        count(.fileEdited(FileKind(url)))
    }

    nonisolated static func nodeCount(_ canvas: String) -> Int {
        let json = try? JSONSerialization.jsonObject(with: Data(canvas.utf8)) as? [String: Any]
        return (json?["nodes"] as? [Any])?.count ?? 0
    }

    nonisolated static func sizeRange(_ nodes: Int) -> String {
        switch nodes {
        case ..<1: "0"
        case ...10: "1-10"
        case ...50: "11-50"
        case ...200: "51-200"
        default: "200+"
        }
    }

    // MARK: - Sending

    func count(_ event: Event) {
        guard isOn == true, !Self.projectKey.isEmpty,
              let id = UserDefaults.standard.string(forKey: Self.idKey) else { return }
        let body = Self.payload(event, id: id, key: Self.projectKey, app: UpdateChecker.current,
                                os: Self.osVersion, date: Date())
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        request.timeoutInterval = 15
        // A lost event is just lost: no queue, no retry.
        let session = session
        Task.detached { _ = try? await session.data(for: request) }
    }

    /// One event as PostHog's capture API takes it. All of it is here: the event's own
    /// properties, the two versions, and three switches that tell PostHog to keep less
    /// (no location lookup, no person profile).
    nonisolated static func payload(_ event: Event, id: String, key: String, app: String, os: String, date: Date) -> [String: Any] {
        var properties: [String: Any] = event.properties
        properties["app_version"] = app
        properties["os_version"] = os
        properties["$lib"] = "likeit"
        properties["$geoip_disable"] = true
        properties["$process_person_profile"] = false
        return [
            "api_key": key,
            "event": event.name,
            "distinct_id": id,
            "timestamp": ISO8601DateFormatter().string(from: date),
            "properties": properties,
        ]
    }

    /// macOS as "15.2": major and minor, no build.
    nonisolated static var osVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)"
    }
}
