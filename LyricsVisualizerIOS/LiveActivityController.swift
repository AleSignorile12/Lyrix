import ActivityKit
import Foundation

/// The one Live Activity (Lock Screen and Dynamic Island). Everything goes through here, one
/// step at a time, so there's never a second one and never an update after the end.
@MainActor
final class LiveActivityController {
    typealias State = LyricsActivityAttributes.ContentState

    /// The id of the activity showing. The activity itself stays outside the main actor.
    private var current: String?
    private var pending: ActivityContent<State>?
    private var sender: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    /// Swiped away by the person: it stays away until they open the app again.
    private var wasDismissed = false

    var isShowing: Bool { current != nil }

    /// Without a fresh update for this long the app is no longer following the song: the card
    /// then shows the title instead of an old line (`isStale`).
    private static let freshness: TimeInterval = 12

    /// Removes what an earlier run of the app left behind. Which ones is decided right now:
    /// the removal runs later, when a new activity may already have started.
    private func removeLeftovers() {
        let old = Activity<LyricsActivityAttributes>.activities.map(\.id).filter { $0 != current }
        guard !old.isEmpty else { return }
        Task { for id in old { await Self.end(id) } }
    }

    /// Carries on with the activity an earlier run left there instead of replacing it: with
    /// two, the Dynamic Island shows one and then swaps to the other. Right after launch iOS may
    /// not list it yet, so look again a little later.
    func appOpened() {
        wasDismissed = false
        adopt()
        removeLeftovers()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.removeLeftovers()
        }
    }

    /// Shows `state`. A new activity can only start while the app is open (an iOS rule).
    func show(_ state: State, canStart: Bool) {
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.freshness))
        if current != nil {
            pending = content
            send()
        } else if canStart, !wasDismissed, ActivityAuthorizationInfo().areActivitiesEnabled {
            current = try? Activity.request(
                attributes: LyricsActivityAttributes(sessionID: UUID().uuidString), content: content, pushType: nil).id
            watch()
            removeLeftovers()
        }
    }

    /// Takes over the activity that an earlier run of the app left there. In the background
    /// (woken by a widget button) it's the only way: a new one can't start.
    func adopt() {
        guard current == nil else { return }
        current = Activity<LyricsActivityAttributes>.activities
            .first { $0.activityState == .active || $0.activityState == .stale }?.id
        watch()
    }

    /// The app is about to sleep. `state` stays in the Dynamic Island and on the Lock Screen,
    /// and turns stale when the song ends. Without `until` nothing is playing: it goes away.
    func rest(_ state: State, until: Date?) async {
        guard let until else { return await end() }
        guard let id = current else { return }
        pending = nil
        await sender?.value
        await Self.update(id, content: ActivityContent(state: state, staleDate: until))
    }

    func end() async {
        guard let id = current else { return }
        current = nil
        pending = nil
        watcher?.cancel()
        await sender?.value
        await Self.end(id)
    }

    /// The app is being closed: like `rest`, but there's no time left for anything but this.
    nonisolated static func restAllNow(last state: State, until: Date?) {
        let content = ActivityContent(state: state, staleDate: until)
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for activity in Activity<LyricsActivityAttributes>.activities {
                if until != nil {
                    await activity.update(content)
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
    }

    /// Sends the newest state only: if updates are slow, the ones in between are skipped.
    private func send() {
        guard sender == nil else { return }
        sender = Task { [weak self] in
            while let self, let id = self.current, let content = self.pending {
                self.pending = nil
                await Self.update(id, content: content)
            }
            self?.sender = nil
        }
    }

    private func watch() {
        watcher?.cancel()
        guard let id = current else { return }
        watcher = Task { [weak self] in
            let dismissed = await Self.waitUntilGone(id)
            guard !Task.isCancelled, let self, self.current == id else { return }
            self.wasDismissed = dismissed
            self.current = nil
            self.pending = nil
        }
    }

    // MARK: - ActivityKit, off the main actor

    @concurrent nonisolated private static func update(_ id: String, content: ActivityContent<State>) async {
        await Activity<LyricsActivityAttributes>.activities.first { $0.id == id }?.update(content)
    }

    @concurrent nonisolated private static func end(_ id: String) async {
        await Activity<LyricsActivityAttributes>.activities.first { $0.id == id }?.end(nil, dismissalPolicy: .immediate)
    }

    /// True if the person swiped it away.
    @concurrent nonisolated private static func waitUntilGone(_ id: String) async -> Bool {
        guard let activity = Activity<LyricsActivityAttributes>.activities.first(where: { $0.id == id }) else { return false }
        for await state in activity.activityStateUpdates {
            if state == .dismissed { return true }
            if state == .ended { return false }
        }
        return false
    }
}
