import AppKit
import SwiftUI

/// What the toast and Settings show about new versions. A release build leaves finding
/// and installing them to Sparkle (SparkleUpdater). Any other build asks the website for
/// the latest release at launch and every 24 h: a version newer than the running one, and
/// not announced before, shows the toast once. An app that `build.sh` made knows its clone,
/// and Update builds the release there (#82).
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    private struct Release: Decodable {
        let version: String
        let url: String
        let tag: String?
    }

    private nonisolated static let site = URL(string: "https://www.likeit.website")!
    private static let announcedKey = "lastAnnouncedVersion"
    private static let shownFor: Duration = .seconds(8)

    /// The version the toast announces; nil while it is hidden.
    @Published private(set) var announced: String?
    /// Settings › Check for updates: what the last check by hand found, or why it failed.
    enum Status: Equatable { case idle, checking, latest, available(String), failed(String) }
    @Published var status: Status = .idle
    /// The version on its way (built in the clone, or downloading), the one that installs
    /// when likeit quits, or why that stopped.
    enum Install: Equatable { case idle, running(String), ready(String), failed(String) }
    @Published var install: Install = .idle
    private var changelog: URL?
    /// The newest release, once a check has found one newer than this app.
    @Published private var newest: (version: String, tag: String)?
    private var dismissTask: Task<Void, Never>?
    private var loop: Task<Void, Never>?
    /// Nil unless this is a release build.
    private var sparkle: SparkleUpdater?
    /// Sparkle found a version it can download, and hasn't been asked to.
    @Published private var downloadable = false
    /// Restart now: quits, installs and opens the new version.
    private var restartHandler: (() -> Void)?
    private var restartConfirmed: Date?
    private var reminder: Task<Void, Never>?

    /// Settings › Update automatically, which only a release build has.
    var updatesItself: Bool { sparkle != nil }
    var updatesAutomatically: Bool {
        get { sparkle?.automatic ?? false }
        set {
            objectWillChange.send()
            sparkle?.automatic = newValue
        }
    }

    func start() {
        guard loop == nil, sparkle == nil else { return }
        if SparkleUpdater.isConfigured {
            sparkle = SparkleUpdater(self)
            return
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: .seconds(24 * 60 * 60))
            }
        }
    }

    /// The running version. Debug: `defaults write com.mathiasbang.likeit
    /// updateCheckCurrentVersion 0.1` pretends to run that version.
    static var current: String {
        UserDefaults.standard.string(forKey: "updateCheckCurrentVersion")
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Settings › Check for updates: says what it found, and keeps the changelog link
    /// for a newer version. It doesn't show the toast.
    func checkNow() async {
        status = .checking
        if let sparkle {
            dismissFailure()
            return sparkle.check()
        }
        guard let release = await Self.fetch() else {
            status = .failed("Couldn't reach likeit.website.")
            return
        }
        guard Self.isNewer(release.version, than: Self.current) else { status = .latest; return }
        found(release)
        status = .available(release.version)
    }

    private func check() async {
        guard let release = await Self.fetch() else { return }
        let defaults = UserDefaults.standard
        guard Self.isNewer(release.version, than: Self.current),
              defaults.string(forKey: Self.announcedKey) != release.version else { return }
        defaults.set(release.version, forKey: Self.announcedKey)
        found(release)
        announce(release.version)
    }

    private func announce(_ version: String) {
        announced = version
        scheduleDismiss(Self.shownFor)
    }

    // MARK: Sparkle

    /// A newer version that isn't downloading: `userAsked` is a check by hand, which
    /// Settings answers; a background one shows the toast, once per version.
    func found(_ version: String, changelog: URL?, downloadable: Bool, userAsked: Bool) {
        self.changelog = changelog
        self.downloadable = downloadable
        if isUpdating { install = .idle }
        status = .available(version)
        let defaults = UserDefaults.standard
        guard !userAsked, defaults.string(forKey: Self.announcedKey) != version else { return }
        defaults.set(version, forKey: Self.announcedKey)
        announce(version)
    }

    /// Downloaded: it installs when likeit quits. Said once, and again each week the app
    /// is left running.
    func ready(_ version: String, changelog: URL?, restart: @escaping () -> Void) {
        self.changelog = changelog
        downloadable = false
        restartHandler = restart
        install = .ready(version)
        announce(version)
        reminder?.cancel()
        reminder = Task { [weak self] in
            while (try? await Task.sleep(for: .seconds(7 * 24 * 60 * 60))) != nil {
                self?.announce(version)
            }
        }
    }

    /// Sparkle gave the update up.
    func cancelReady() {
        guard case .ready = install else { return }
        reminder?.cancel()
        restartHandler = nil
        announced = nil
        install = .idle
    }

    /// The quit comes first, with its question about unsaved work: cancelled, Sparkle
    /// hears nothing, so a later quit doesn't reopen the app.
    func restartNow() {
        guard let restartHandler, AppModel.shared.prepareToTerminate() else { return }
        restartConfirmed = .now
        restartHandler()
    }

    /// True for the quit Sparkle sends right after `restartNow`, so it doesn't ask again.
    func takeRestartConfirmation() -> Bool {
        defer { restartConfirmed = nil }
        return restartConfirmed.map { $0.timeIntervalSinceNow > -10 } ?? false
    }

    private func found(_ release: Release) {
        changelog = URL(string: release.url, relativeTo: Self.site)?.absoluteURL
        newest = release.tag.flatMap { Self.isReleaseTag($0) ? (release.version, $0) : nil }
    }

    /// The tag goes into a shell command: only one that reads as a version, like "v1.2.2".
    nonisolated static func isReleaseTag(_ tag: String) -> Bool {
        tag.range(of: #"^v\d+(\.\d+)*$"#, options: .regularExpression) != nil
    }

    private nonisolated static func fetch() async -> Release? {
        var request = URLRequest(url: site.appendingPathComponent("latest.json"))
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Release.self, from: data)
    }

    /// Numeric, component by component: "1.10" is newer than "1.9".
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    private func scheduleDismiss(_ after: Duration) {
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            // A downloaded app may be left running for weeks: the 8 s aren't counted while
            // another app is in front, where the toast would go unseen.
            while self?.sparkle != nil, !NSApp.isActive, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
            }
            try? await Task.sleep(for: after)
            guard !Task.isCancelled else { return }
            self?.announced = nil
        }
    }

    /// Hovering keeps the toast; leaving gives it a short grace period again.
    func hold(_ hovering: Bool) {
        guard announced != nil else { return }
        if hovering { dismissTask?.cancel() } else { scheduleDismiss(.seconds(3)) }
    }

    func openChangelog() {
        if let changelog { NSWorkspace.shared.open(changelog) }
        else { NSWorkspace.shared.open(Self.site.appendingPathComponent("changelog")) }
        dismissTask?.cancel()
        announced = nil
    }

    // MARK: Update from the clone

    /// The clone this app was built from, stamped by `build.sh`. Nil for any other build
    /// (`swift run`, a copy without git), which then has no Update.
    private static let clone = Bundle.main.object(forInfoDictionaryKey: "LikeitSourceRepository") as? String

    var canUpdate: Bool { downloadable || (Self.clone != nil && newest != nil) }

    /// Sparkle downloads it, to install when likeit quits. From a clone: brings its main to
    /// the release's tag, builds it and relaunches. The clone is left alone unless it's on
    /// main with nothing uncommitted.
    func update() {
        if let sparkle {
            dismissTask?.cancel()
            announced = nil
            dismissFailure()
            return sparkle.download()
        }
        guard let clone = Self.clone, let newest, !isUpdating else { return }
        dismissTask?.cancel()
        announced = nil
        install = .running(newest.version)
        Task {
            do {
                try await Self.build(newest.tag, in: clone)
                relaunch()
            } catch {
                install = .failed(error.localizedDescription)
            }
        }
    }

    var isUpdating: Bool {
        if case .running = install { true } else { false }
    }

    func dismissFailure() {
        if case .failed = install { install = .idle }
    }

    private nonisolated static func build(_ tag: String, in clone: String) async throws {
        let name = (clone as NSString).abbreviatingWithTildeInPath
        guard FileManager.default.fileExists(atPath: clone) else {
            throw Failure("The clone this app was built from, \(name), is gone.")
        }
        let branch = try await run("git rev-parse --abbrev-ref HEAD", in: clone)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard branch == "main" else {
            throw Failure("\(name) is on \(branch). Switch it to main to update.")
        }
        let changes = try await run("git status --porcelain --untracked-files=no", in: clone)
        guard changes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure("\(name) has uncommitted changes. Commit or stash them to update.")
        }
        // build.sh only replaces the app after a build that succeeded.
        try await run("git fetch --quiet --tags origin && git merge --ff-only --quiet \(tag) && ./build.sh", in: clone)
    }

    /// Opens the freshly installed app once this one has quit.
    private func relaunch() {
        let script = "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; open \"$0\""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
        // Only reached when quitting was cancelled: don't reopen at some later quit.
        process.terminate()
        install = .idle
        AppModel.shared.session.showToast("Quit and reopen likeit to finish updating")
    }

    /// Runs a command in the user's login shell, as from Terminal, so Swift and git are
    /// on PATH. Output goes to a file, not a pipe: a build prints more than a pipe holds.
    @discardableResult
    private nonisolated static func run(_ command: String, in directory: String) async throws -> String {
        let log = FileManager.default.temporaryDirectory.appending(path: "likeit-update-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: log) }
        let handle = try FileHandle(forWritingTo: log)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in continuation.resume() }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
        try? handle.close()
        let output = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        guard process.terminationStatus == 0 else {
            // The last lines say what went wrong (a git message or a compiler error).
            let lines = output.split(separator: "\n").suffix(3).joined(separator: " ")
            throw Failure(lines.isEmpty ? "\(command) failed." : lines)
        }
        return output
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}

/// The pill at the bottom right, over whatever tab is in front.
struct UpdateToast: View {
    @ObservedObject var checker = UpdateChecker.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch checker.install {
            case .running(let version):
                pill { Text("\(checker.updatesItself ? "Downloading" : "Updating to") likeit \(version)…") }
            case .failed(let message):
                Button { checker.dismissFailure() } label: {
                    pill { Text("Update failed: \(message)").lineLimit(3).frame(maxWidth: 420, alignment: .leading) }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Dismisses the message")
            case .ready(let version):
                if checker.announced != nil {
                    notice("likeit \(version) installs when you quit") {
                        action("Restart now", label: "Restart now to install likeit \(version)") { checker.restartNow() }
                    }
                }
            case .idle:
                if let version = checker.announced {
                    notice("likeit \(version) is out") {
                        if checker.canUpdate {
                            action("Update", label: "Update to likeit \(version)") { checker.update() }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .animation(.easeOut(duration: 0.18), value: checker.announced)
        .animation(.easeOut(duration: 0.18), value: checker.install)
    }

    /// The message, which opens the changelog, and what can be done about it.
    private func notice(_ message: String, @ViewBuilder action: () -> some View) -> some View {
        pill {
            HStack(spacing: 12) {
                Button { checker.openChangelog() } label: {
                    Text("\(message) · What's new")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(message). What's new")
                action()
            }
        }
        .onHover { checker.hold($0) }
    }

    private func action(_ title: String, label: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title)
                .foregroundStyle(Color(hex: Brand.accentHex))
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color(hex: Brand.onAccentHex)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func pill(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .font(.app(size: 13, weight: .medium))
            .foregroundStyle(Color(hex: Brand.onAccentHex))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 17).fill(Color(hex: Brand.accentHex)))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
            .padding(20)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
    }
}
