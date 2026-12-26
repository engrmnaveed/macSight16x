// SPDX-License-Identifier: Apache-2.0

/// Has a page of who runs read again soon, while what it says of that may soon be otherwise with nothing to tell it so
/// (`SessionsGoingOn.mayChangeSoon`): a second after the read, then two, four and so on, and never less often than once
/// a minute.
///
/// An agent that is found in Sight's first seconds, or one that has just started, is then listed when it can be, and
/// not a minute later. A state that lasts costs little more than the minute's own reads.
@MainActor
final class DaySoonAgain {
    private let wait: @Sendable (Duration) async -> Void

    /// How many waits in a row ran out with it still so. A read that new data asked for makes no wait longer: there is
    /// one a second in Sight's first seconds, and the last of them would leave a minute's wait.
    private var times = 0

    /// The wait for the next read. Tests wait for it.
    private(set) var waiting: Task<Void, Never>?

    /// Makes one that waits for nothing yet. `wait` returns once so much time has passed, or when its task is
    /// cancelled: a test passes one it ends itself.
    init(wait: @escaping @Sendable (Duration) async -> Void) {
        self.wait = wait
    }

    /// Waits on a clock that stands still while the Mac sleeps.
    nonisolated static func wait(for pause: Duration) async {
        try? await Task.sleep(for: pause, tolerance: pause / 4, clock: .suspending)
    }

    /// How long the wait is after so many in a row.
    nonisolated static func pause(after times: Int) -> Duration {
        .seconds(times < 6 ? 1 << max(times, 0) : 60)
    }

    /// A read was shown. Asks for the next one after the wait, where what it gave may soon be otherwise.
    func shown(mayChangeSoon: Bool, _ ask: @escaping @MainActor () -> Void) {
        waiting?.cancel()
        waiting = nil
        guard mayChangeSoon else {
            times = 0
            return
        }
        let (pause, wait) = (Self.pause(after: times), wait)
        waiting = Task { [weak self] in
            await wait(pause)
            if !Task.isCancelled {
                self?.times += 1
                ask()
            }
        }
    }

    /// The page is out of sight, or its day is over: nothing is asked for.
    func stop() {
        waiting?.cancel()
        waiting = nil
        times = 0
    }
}
