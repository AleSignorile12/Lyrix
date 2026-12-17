import Foundation
import Synchronization

/// Runs blocking system code on its own thread and stops waiting after `limit`.
///
/// Blocked code can't be cancelled, so a hung call is abandoned (it keeps its thread
/// until it returns). Needed for macOS's Automation check, which on 14 Dec sometimes
/// never returned while Spotify was playing and froze all polling.
nonisolated func withTimeLimit<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () -> T) async -> T? {
    await withCheckedContinuation { continuation in
        let once = Once(continuation)
        Thread.detachNewThread { once.resume(work()) }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit.seconds) { once.resume(nil) }
    }
}

private nonisolated final class Once<T: Sendable>: Sendable {
    private let continuation: Mutex<CheckedContinuation<T?, Never>?>
    init(_ continuation: CheckedContinuation<T?, Never>) { self.continuation = Mutex(continuation) }
    func resume(_ value: T?) {
        continuation.withLock { waiting in
            waiting?.resume(returning: value)
            waiting = nil
        }
    }
}
