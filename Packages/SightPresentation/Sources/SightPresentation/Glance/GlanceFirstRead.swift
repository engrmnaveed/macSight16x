// SPDX-License-Identifier: Apache-2.0

/// The wait of Glance's first read at an opening for the call that says the day was brought (views.md §16.3).
///
/// Where a feed is told of new data (`GlanceActorsFeed.Refresh.whenTold`), whoever brings it does so at an opening too,
/// and calls once it is there. A read before that would show the day as it was up to a minute ago, and a second one
/// would follow in a moment. So the first read waits for the call, and no longer than `limit`: with none by then, as
/// while the store is busy, it reads what is there, and the call is read when it comes.
///
/// It is one wait for each opening. A dropdown opened meanwhile neither ends it nor begins another.
@MainActor
final class GlanceFirstRead {
    /// How long the first read waits for the call.
    nonisolated static let limit = Duration.seconds(1)

    /// Whether the first read of this opening waits still.
    private(set) var isAwaited = false

    private let waitForLimit: @Sendable () async -> Void
    private(set) var wait: Task<Void, Never>?

    /// Makes one that waits for nothing yet. A test passes a limit it ends itself. It returns once the limit has
    /// passed, or when its task is cancelled.
    init(waitForLimit: @escaping @Sendable () async -> Void) {
        self.waitForLimit = waitForLimit
    }

    /// Begins the wait. `limitPassed` is called once, unless the wait was ended before.
    func begin(limitPassed: @escaping @MainActor () -> Void) {
        end()
        isAwaited = true
        wait = Task { [weak self, waitForLimit] in
            await waitForLimit()
            guard !Task.isCancelled, let self else { return }
            isAwaited = false
            limitPassed()
        }
    }

    /// Ends the wait: the call came, or Glance closed.
    func end() {
        isAwaited = false
        wait?.cancel()
        wait = nil
    }

    /// Returns after `limit`, or when its task is cancelled.
    nonisolated static func waitForLimit() async {
        try? await Task.sleep(for: limit)
    }
}
