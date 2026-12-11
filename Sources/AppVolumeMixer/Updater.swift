import AppKit
import Observation
import Sparkle

/// Sparkle auto-updates. Checks daily against appcast.xml in the GitHub repo (see Info.plist SUFeedURL) and,
/// by default, downloads updates in the background and installs them when the app quits or relaunches.
@Observable @MainActor
final class Updater: NSObject, SPUStandardUserDriverDelegate {
    @ObservationIgnored private var controller: SPUStandardUpdaterController?

    var checksAutomatically = false {
        didSet { controller?.updater.automaticallyChecksForUpdates = checksAutomatically }
    }

    var installsAutomatically = false {
        didSet { controller?.updater.automaticallyDownloadsUpdates = installsAutomatically }
    }

    let versionDescription: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }()

    override init() {
        super.init()
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil,
                                                      userDriverDelegate: self)
        self.controller = controller
        checksAutomatically = controller.updater.automaticallyChecksForUpdates
        installsAutomatically = controller.updater.automaticallyDownloadsUpdates
    }

    func checkForUpdates() {
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }

    // MARK: SPUStandardUserDriverDelegate

    /// A menu bar app has no Dock icon; let Sparkle show scheduled update alerts without stealing focus abruptly.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool,
                                                               forUpdate update: SUAppcastItem,
                                                               state: SPUUserUpdateState) {
        // Bring the update window in front of other apps' windows.
        MainActor.assumeIsolated { NSApp.activate() }
    }
}
