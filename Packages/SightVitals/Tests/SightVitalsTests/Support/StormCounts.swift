// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals

/// What a storm test counts on a sampler on the test's clock, and the bounds the design allows
/// (docs/engineering/architecture.md §6.3).
struct StormCounts {
    let passes: Int
    let takes: Int
    let arrivals: Int
    let asks: Int
    let factReads: Int

    /// Counts now, to compare with later.
    static func now(_ run: SamplerRun) async -> StormCounts {
        await StormCounts(
            passes: run.sampler.passes,
            takes: run.sampler.requestTakes,
            arrivals: run.sampler.arrivalsServed,
            asks: run.sampler.askCount,
            factReads: run.sampler.factAskCount
        )
    }

    /// What happened since `before`.
    func since(_ before: StormCounts) -> StormCounts {
        StormCounts(
            passes: passes - before.passes,
            takes: takes - before.takes,
            arrivals: arrivals - before.arrivals,
            asks: asks - before.asks,
            factReads: factReads - before.factReads
        )
    }

    /// The notes are taken once at the first call's arrival, and then at the pass at each of the storm's `seconds`
    /// whole seconds: never twice in a second.
    static func takes(seconds: Int) -> Int {
        seconds + 1
    }

    /// The most passes of the run loop a storm of `seconds` seconds can cause: one at each whole second; one for
    /// each arrival, which can cut a longer sleep short (at most `arrivalBound`: the first, and the one after a pass
    /// that found the line empty and went back to sleeping until the source's own slot); and one for each request
    /// for capabilities and each facts read, which an answer can leave to start at once, in a pass of its own, as one
    /// that comes after the next second's pass does (`VitalsSamplerLateAnswerTests`). Nothing else wakes the loop
    /// while notes keep coming: they are taken at the next whole second, which the loop is already sleeping until.
    ///
    /// With `factsInTime`, for a storm in which each second's facts read was answered before the next second began,
    /// no facts read had a pass of its own, and one that did, or an answer that woke the loop for nothing, is over
    /// the bound.
    func passBound(seconds: Int, factsInTime: Bool = false) -> Int {
        seconds + arrivals + asks + (factsInTime ? 0 : factReads)
    }

    /// The most arrivals a storm can cause: the first call's, and one more if that first take emptied the line
    /// before the burst ended, so that the next pass armed it again. From then on the line stays quiet.
    static let arrivalBound = 2
}
