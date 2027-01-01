// SPDX-License-Identifier: Apache-2.0

/// One wait for an answer to a person's check. Time the Mac spends asleep counts too.
@MainActor
final class CheckLimit {
    let deadline: ContinuousClock.Instant
    /// The library hands this over only once it takes the question.
    var cancel: (() -> Void)?
    private let alarm: Task<Void, Never>

    init(
        since press: ContinuousClock.Instant, sleep: @escaping @MainActor (ContinuousClock.Instant) async -> Void,
        wake: @escaping @MainActor () -> Void
    ) {
        deadline = press + .seconds(120)
        alarm = Task { [deadline] in
            await sleep(deadline)
            guard !Task.isCancelled else { return }
            wake()
        }
    }

    deinit {
        alarm.cancel()
    }
}
