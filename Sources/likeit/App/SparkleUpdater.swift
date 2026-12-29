import Foundation
import Sparkle

/// Sparkle in a release build (`build.sh --release` puts the feed and its public key in
/// Info.plist), with the likeit toast and Settings instead of Sparkle's windows. With
/// "Update automatically" on, a new version is downloaded in the background and installs
/// when likeit quits; off, nothing is downloaded until Update. Background checks fail
/// quietly, checks and downloads the user asked for say why.
@MainActor
final class SparkleUpdater: NSObject {
    /// Other builds don't start Sparkle at all: a clone build must never be replaced.
    static var isConfigured: Bool {
        ["SUFeedURL", "SUPublicEDKey"].allSatisfy { Bundle.main.object(forInfoDictionaryKey: $0) != nil }
    }

    private unowned let checker: UpdateChecker
    private var updater: SPUUpdater!
    /// The user pressed Update: the next version found is downloaded without asking again.
    private var wantsInstall = false
    /// The version found or downloading, and its page in the appcast.
    private var found: (version: String, changelog: URL?) = ("", nil)

    init(_ checker: UpdateChecker) {
        self.checker = checker
        super.init()
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        do {
            try updater.start()
            // Sparkle's own schedule is once a day, and a restart doesn't reset it.
            if updater.automaticallyChecksForUpdates { updater.checkForUpdatesInBackground() }
        } catch {
            NSLog("Sparkle didn't start: %@", error.localizedDescription)
        }
    }

    var automatic: Bool {
        get { updater.automaticallyDownloadsUpdates }
        set { updater.automaticallyDownloadsUpdates = newValue }
    }

    /// Settings › Check for updates.
    func check() {
        guard updater.canCheckForUpdates else {
            checker.status = .failed("likeit is busy with an update. Try again in a moment.")
            return
        }
        updater.checkForUpdates()
    }

    /// Update: looks again, as the feed may have moved on, and downloads what it finds.
    func download() {
        guard updater.canCheckForUpdates else {
            checker.install = .failed("likeit is busy with an update. Try again in a moment.")
            return
        }
        wantsInstall = true
        checker.install = .running(found.version)
        updater.checkForUpdates()
    }

    private func remember(_ item: SUAppcastItem) {
        found = (item.displayVersionString, item.infoURL)
    }
}

extension SparkleUpdater: SPUUpdaterDelegate {
    /// An automatic download is done. Sparkle installs it when the app quits; the block
    /// does so now and reopens.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock: @escaping () -> Void) -> Bool {
        remember(item)
        checker.ready(found.version, changelog: found.changelog, restart: immediateInstallationBlock)
        return true
    }

    /// What's new opens the page in the browser.
    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem) -> Bool {
        false
    }
}

extension SparkleUpdater: SPUUserDriver {
    /// Not asked: Info.plist turns the checks on.
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

    /// A version the automatic download didn't take care of: a check by hand, automatic
    /// updates off, or an install that needs a password.
    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        remember(appcastItem)
        if appcastItem.isInformationOnlyUpdate {
            wantsInstall = false
            checker.found(found.version, changelog: found.changelog, downloadable: false, userAsked: state.userInitiated)
            reply(.dismiss)
        } else if state.stage == .installing {
            wantsInstall = false
            checker.ready(found.version, changelog: found.changelog) { reply(.install) }
        } else if wantsInstall || (state.userInitiated && automatic && state.stage == .notDownloaded) {
            wantsInstall = true
            checker.status = .available(found.version)
            checker.install = .running(found.version)
            reply(.install)
        } else {
            checker.found(found.version, changelog: found.changelog, downloadable: true, userAsked: state.userInitiated)
            reply(.dismiss)
        }
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        wantsInstall = false
        checker.ready(found.version, changelog: found.changelog) { reply(.install) }
    }

    /// The app is still running: something held the quit back, and Restart now tries again.
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
                              retryTerminatingApplication: @escaping () -> Void) {
        if !applicationTerminated {
            checker.ready(found.version, changelog: found.changelog, restart: retryTerminatingApplication)
        }
    }

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        let reason = ((error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)
            .flatMap { SPUNoUpdateFoundReason(rawValue: $0.int32Value) }
        // A newer version this Mac can't run is not "the latest version".
        let latest = reason == .onLatestVersion || reason == .onNewerThanLatestVersion
        checker.status = latest ? .latest : .failed(error.localizedDescription)
        wantsInstall = false
        if checker.isUpdating { checker.install = .idle }
        acknowledgement()
    }

    /// Sparkle only reports errors of what the user saw or asked for.
    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        if checker.isUpdating {
            checker.status = .idle
            checker.install = .failed(error.localizedDescription)
        } else if checker.status == .checking {
            checker.status = .failed(error.localizedDescription)
        }
        wantsInstall = false
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        wantsInstall = false
        if checker.isUpdating { checker.install = .idle }
        if checker.status == .checking { checker.status = .idle }
        checker.cancelReady()
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    // Progress and release notes aren't shown.
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}
    func showDownloadInitiated(cancellation: @escaping () -> Void) {}
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
    func showDownloadDidReceiveData(ofLength length: UInt64) {}
    func showDownloadDidStartExtractingUpdate() {}
    func showExtractionReceivedProgress(_ progress: Double) {}
}
