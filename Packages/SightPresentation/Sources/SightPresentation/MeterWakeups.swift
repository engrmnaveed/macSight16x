// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightVitals

/// Tells from the sampler's updates when one wakeup's reads of the meter's sources are in, so the meter's picture is
/// worked out once per wakeup and not once per source (spike S5 §6).
///
/// The sampler starts every read that is due at a wakeup in one pass, and dates each sample when its read began
/// (`MetricSample.time`), so the samples of one wakeup are dated within microseconds of each other, and wakeups are a
/// second or more apart. A sample within `spread` of the open wakeup belongs to it. A wakeup is complete when every
/// meter source that is available has either a sample or a failed read in it; then the picture is worked out.
///
/// A wakeup that never completes, because a read hangs or only one source was read (a read a source asked for while
/// nobody watches), is shown when the next wakeup's first sample comes. A source that becomes unavailable is shown at
/// once, as its row goes unlit, and so is a failed read or a sample that comes outside any open wakeup.
struct MeterWakeups: Sendable {
    /// How far apart two samples may be dated and still belong to one wakeup: half the sampler's one-second grid.
    static let spread: TimeInterval = 0.5

    /// The meter's sources. Updates of any other source are not the meter's.
    let sources: Set<MetricSourceID>

    /// The meter's sources that can read, as their capabilities last said: those a wakeup waits for.
    private(set) var expected: Set<MetricSourceID>

    /// The wakeup whose reads are coming in: when its first sample was dated, and which sources are in.
    private var open: (time: Date, arrived: Set<MetricSourceID>)?

    /// When the last wakeup that was worked out was dated.
    private var shownAt: Date?

    /// Starts with the sources that can read now.
    init(sources: Set<MetricSourceID> = MeterSources.all, available: Set<MetricSourceID>) {
        self.sources = sources
        expected = available.intersection(sources)
    }

    /// Takes one update, and says whether to work the picture out now.
    mutating func take(_ update: VitalsUpdate) -> Bool {
        switch update {
        case let .sampled(sample) where sources.contains(sample.source):
            return arrived(sample.source, at: sample.time)
        case let .missed(source, _) where sources.contains(source):
            return arrived(source, at: nil)
        case let .capabilitiesChanged(source, capabilities) where sources.contains(source):
            guard capabilities.isAvailable else {
                expected.remove(source)
                open = nil
                return true
            }
            expected.insert(source)
            return false
        case .historyErased:
            // What is in of the open wakeup is erased. The next one has every source's read.
            open = nil
            return false
        default:
            return false
        }
    }

    /// A source's read is in, dated when it began, or `nil` for one that failed.
    private mutating func arrived(_ source: MetricSourceID, at time: Date?) -> Bool {
        if var wakeup = open, time.map({ Self.isSameWakeup($0, wakeup.time) }) ?? true {
            wakeup.arrived.insert(source)
            guard wakeup.arrived.isSuperset(of: expected) else {
                open = wakeup
                return false
            }
            open = nil
            shownAt = wakeup.time
            return true
        }
        // A failed read with no wakeup open, or a late read of a wakeup already worked out: its row may change now.
        guard let time else { return true }
        if let shownAt, Self.isSameWakeup(time, shownAt) {
            return true
        }
        // A new wakeup. One still open never completed: work it out now, with what it has.
        let unfinished = open != nil
        if Set([source]).isSuperset(of: expected) {
            open = nil
            shownAt = time
            return true
        }
        open = (time, [source])
        return unfinished
    }

    private static func isSameWakeup(_ one: Date, _ other: Date) -> Bool {
        abs(one.timeIntervalSince(other)) <= spread
    }
}
