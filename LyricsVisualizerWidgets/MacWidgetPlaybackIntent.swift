import AppIntents
import AppKit
import WidgetKit

// MARK: - Interactive Playback Intent

struct MacWidgetPlaybackIntent: AppIntent {
    static let title: LocalizedStringResource = "Control Lyrix Playback"

    @Parameter(title: "Action")
    var action: String

    init() { self.action = "playPause" }
    init(action: String) { self.action = action }

    func perform() async throws -> some IntentResult {
        if action == "playPause",
           let bundleID = WidgetSnapshotStore.load().providerBundleID,
           !bundleID.isEmpty,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
        }
        DistributedNotificationCenter.default().postNotificationName(
            WidgetSnapshotStore.commandNotification,
            object: action,
            userInfo: nil,
            deliverImmediately: true
        )
        return .result()
    }
}
