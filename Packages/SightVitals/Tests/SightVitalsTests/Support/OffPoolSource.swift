// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals

/// Reads through an off-pool reader, as a source whose read can block does, and answers with the number of reads
/// that have run. One read, chosen by its number, blocks until the test releases `stuck`.
final class OffPoolSource: MetricSource {
    let id: MetricSourceID
    let reader: OffPoolReader
    private let rule: SamplingRule
    private let stuck: StuckRead?
    private let stuckRead: Int
    private let runs = RunCount()

    /// Makes a source read through `reader`. Its read number `stuckRead`, counted from one, blocks on `stuck`.
    init(
        _ id: MetricSourceID,
        reader: OffPoolReader,
        rule: SamplingRule = .standard,
        stuck: StuckRead? = nil,
        onRead stuckRead: Int = 1
    ) {
        self.id = id
        self.reader = reader
        self.rule = rule
        self.stuck = stuck
        self.stuckRead = stuckRead
    }

    func capabilities() -> SourceCapabilities {
        StandIn.coverage(rule)
    }

    func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let (runs, stuck, stuckRead) = (runs, stuck, stuckRead)
        return try await reader.run { () throws(SampleFailure) in
            // Reads run one at a time on the reader, so the count is this read's number.
            runs.add()
            let read = runs.value
            if read == stuckRead {
                stuck?.block()
            }
            return [StandIn.metric: .known(Double(read))]
        }
    }
}
