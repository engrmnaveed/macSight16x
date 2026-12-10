// SPDX-License-Identifier: Apache-2.0

/// A byte counter carried back past the sample hour, for the history.
///
/// The counter counts since boot, so it is carried back by its own rate to the moment the Mac booted, where it reads
/// zero, and before that it is the counter of the session before, which ends at the boot and was running for as long
/// as the table reaches. Nothing in the hour changes: the count at the hour's start is the start of the table.
///
/// The rate is read four times in every ten minutes and counted as steady for those ten minutes, so the table stays
/// small, and the count is a straight line within a step. Every step's bytes are scaled by one share for the whole
/// table, which makes the count since boot add up to what the hour begins with: the rate is made up before the hour,
/// and the counter must still start at zero.
struct CounterHistory: Sendable {
    /// The seconds each step of the table covers.
    static let step = 600

    private static let samples = [75, 225, 375, 525]

    /// The count at the hour's start.
    private let startCount: Double
    /// The share by which a step's bytes are scaled so that the boot reads zero.
    let scale: Double
    /// The seconds before "now" of the boot.
    private let boot: Int
    /// The bytes the rate counts from the hour's start back to the start of each step, one more than there are steps.
    private let cumulative: [Double]
    /// The bytes the rate counts in each step.
    private let steps: [Double]
    /// The count of the session before at the boot: what the table reaches back to adds up to it.
    private let beforeBoot: Double

    /// Carries `counter` back to `reach` seconds before "now", with the Mac booted `uptime` seconds before "now".
    init(counter: DemoCounter, uptime: Int, reach: Int) {
        let hour = DemoVitals.hourSeconds
        let start = counter.count(secondsBeforeNow: hour)
        let stepCount = max(1, (max(reach, uptime) - hour + Self.step - 1) / Self.step)
        var steps: [Double] = []
        var cumulative = [0.0]
        steps.reserveCapacity(stepCount)
        cumulative.reserveCapacity(stepCount + 1)
        for index in 0 ..< stepCount {
            let from = hour + index * Self.step
            let mean = Self.samples.reduce(0.0) { $0 + counter.rate(secondsBeforeNow: from + $1) } / 4
            steps.append(mean * Double(Self.step))
            cumulative.append(cumulative[index] + mean * Double(Self.step))
        }
        startCount = start
        boot = uptime
        self.steps = steps
        self.cumulative = cumulative
        let atBoot = Self.bytes(at: uptime, hour: hour, cumulative: cumulative, steps: steps)
        let scale = atBoot > 0 ? start / atBoot : 1
        self.scale = scale
        beforeBoot = start + scale * ((cumulative.last ?? 0) - atBoot)
    }

    /// The count a number of seconds before "now", more than an hour before it, in whole bytes.
    func count(secondsBeforeNow seconds: Int) -> Double {
        let hour = DemoVitals.hourSeconds
        let counted = Self.bytes(at: seconds, hour: hour, cumulative: cumulative, steps: steps)
        if seconds <= boot {
            return max(0, startCount - scale * counted).rounded()
        }
        let atBoot = Self.bytes(at: boot, hour: hour, cumulative: cumulative, steps: steps)
        return max(0, beforeBoot - scale * (counted - atBoot)).rounded()
    }

    /// The bytes the rate counts between the hour's start and a number of seconds before "now".
    private static func bytes(at seconds: Int, hour: Int, cumulative: [Double], steps: [Double]) -> Double {
        let back = max(0, seconds - hour)
        let index = min(back / step, steps.count - 1)
        let within = Double(min(back - index * step, step)) / Double(step)
        return cumulative[index] + steps[index] * within
    }
}
