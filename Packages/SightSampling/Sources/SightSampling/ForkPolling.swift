// SPDX-License-Identifier: Apache-2.0

/// When the fork watch reads a child it found again (architecture §16.9): at once, then every 2 ms up to 100 ms after
/// it was found, then every 10 ms up to a second, then never: from there the pass has it.
///
/// A short-lived child (a tool an agent runs, that connects and exits) is caught while it lives; one that stays costs
/// at most 140 reads, then nothing more than any process. Slots are counted from the moment the child was found, and
/// a read that came late (a look held the fork watch) is not made up: the next is the first slot after it.
public enum ForkPolling {
    /// The time between reads while a child is young.
    public static let fastInterval: Duration = .milliseconds(2)

    /// How long after it was found a child is read every `fastInterval`.
    public static let fastSpan: Duration = .milliseconds(100)

    /// The time between reads after that.
    public static let slowInterval: Duration = .milliseconds(10)

    /// How long after it was found a child is read at all.
    public static let span: Duration = .seconds(1)

    /// When a child found at `found` and last read at `last` is read next, or `nil` once it is left to the pass.
    public static func next(found: Duration, after last: Duration) -> Duration? {
        let age = max(.zero, last - found)
        let next: Duration = if age < fastSpan {
            found + slot(after: age, step: fastInterval)
        } else {
            found + fastSpan + slot(after: age - fastSpan, step: slowInterval)
        }
        return next - found <= span ? next : nil
    }

    /// The first whole multiple of `step` strictly after `age`.
    static func slot(after age: Duration, step: Duration) -> Duration {
        let count = max(.zero, age).nanoseconds / step.nanoseconds + 1
        return .nanoseconds(count * step.nanoseconds)
    }
}
