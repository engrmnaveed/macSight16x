// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a run's own coverage table lets be stored for it, as `ProviderCapabilities.contradictions(in:)` holds a
/// provider's records to the provider's table. The pipeline leaves out what the store would refuse by the same rule.
public extension FlowRun {
    /// Whether the run's provider looks at intervals. One that is told of every connection has exact times and no
    /// looks.
    var hasLooks: Bool {
        coverage.existence == .sampled
    }

    /// Why a connection's final counts are not known when it ended inside a gap: no counts at all from this run, or
    /// none for this connection.
    var bytesReasonInsideGap: UnknownCode {
        coverage.bytes == .unavailable ? .notCovered : .notReported
    }

    /// Whether a connection's facts stay within the run's table: its own source; a value only where there is coverage,
    /// and "not covered" only where there is none; an exact start or end only from a provider that has them; a name
    /// only from a source the run has; and `sighted` exactly for a provider that looks. A far end or a host not kept is
    /// Sight's choice, not the provider's, and is always allowed.
    func allows(_ facts: FlowFacts) -> Bool {
        let hasExactTime = facts.firstSeenIsStart || facts.end?.isExact == true
        return facts.source == source
            && (facts.sighted != nil) == hasLooks
            && allows(facts.process, coverage.process)
            && allows(facts.direction, coverage.direction)
            && allows(facts.bytes, coverage.bytes)
            && (facts.isFarEndNotKept || allows(facts.remote, coverage.remoteAddress))
            && (facts.isFarEndNotKept || allows(facts.hostName, coverage.hostName))
            && (facts.hostName.value.map { nameSources.contains($0.source) } ?? true)
            && (!hasExactTime || coverage.startAndEnd == .exact)
    }

    private func allows(_ fact: FlowFact<some Any>, _ coverage: Coverage) -> Bool {
        fact.observed.map(coverage.allows) ?? false
    }
}
