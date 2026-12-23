// SPDX-License-Identifier: Apache-2.0

import NetworkExtension

/// The one place the filter builds a verdict about a flow's data (ruling K3; Scripts/check-watch-only pins this file,
/// and refuses the names used here in every other file). It has three answers, and each lets every byte go:
///
/// - a new flow in a data mode goes on, and the system is asked to show the filter the bytes the plan names, in each
///   direction the plan watches (`newFlow`);
/// - a chunk the mode still watches is passed whole, every byte the system showed, and the next fixed number of bytes
///   (`PeekSize`, at most 1 MiB) is asked for (`chunk`, with `ChunkAnswer`);
/// - the complete callbacks, and a chunk the mode no longer watches, allow the rest of the flow (`allowRest`).
///
/// It is never given a byte of the data: a chunk comes to it as its length, an `Int`. **Verify** on the test Mac: that
/// the number of bytes passed counts from the start of the chunk shown, not of the flow, and whether the system waits
/// for a whole peek before it shows a chunk (Dt1). Either could hold up a flow; hence the lab port first, and ten
/// minutes.
///
/// It is also the one place that sets how often the system reports a flow while it is open (piece E3): on every verdict
/// the filter gives, that of a flow allowed outright included (`setRate`), and with no reports asked for (`never`)
/// written out like the rest. Were the system to hand out one verdict object twice, a rate could otherwise outlast the
/// mode that asked for it. The rate says when the filter is told of a flow, never what becomes of the flow. It is set
/// in the four exact spellings below and in no other, which the check holds.
enum DataVerdicts {
    /// A new flow's verdict in a data mode: the flow goes on, and the system shows the filter, in each direction the
    /// plan watches, the first bytes of the plan's size.
    static func newFlow(watching plan: PeekPlan) -> NEFilterNewFlowVerdict {
        let inbound = plan.peek(.inbound)
        let outbound = plan.peek(.outbound)
        return .filterDataVerdict(
            withFilterInbound: inbound != nil,
            peekInboundBytes: inbound?.bytes ?? 0,
            filterOutbound: outbound != nil,
            peekOutboundBytes: outbound?.bytes ?? 0
        )
    }

    /// A chunk's verdict, from the number of bytes the system showed (`shown`): with `passAll`, every one of them
    /// passes and the next bytes of the step's fixed size are asked for; with `allowRest`, the rest of the flow is
    /// allowed. Either way with the step's rate.
    static func chunk(_ shown: Int, _ step: DataStep) -> NEFilterDataVerdict {
        switch step {
        case let .passAll(peek):
            let answer = ChunkAnswer(shown: shown, peek: peek)
            let verdict = NEFilterDataVerdict(passBytes: answer.passing, peekBytes: answer.seeing)
            setRate(step.rate, on: verdict)
            return verdict
        case let .allowRest(rate):
            return allowRest(reporting: rate)
        }
    }

    /// Allows the rest of the flow, and watches it no more: the complete callbacks' verdict, and the one that stops
    /// watching. The system is asked to report the flow from then on at `rate`.
    static func allowRest(reporting rate: ReportRate) -> NEFilterDataVerdict {
        let verdict = NEFilterDataVerdict.allow()
        setRate(rate, on: verdict)
        return verdict
    }

    /// Sets how often the system reports a new flow while it is open. The provider calls it on each verdict it gives a
    /// new flow, watched or allowed outright.
    static func setRate(_ rate: ReportRate, on verdict: NEFilterNewFlowVerdict) {
        switch rate {
        case .never: verdict.statisticsReportFrequency = .none
        case .low: verdict.statisticsReportFrequency = .low
        case .medium: verdict.statisticsReportFrequency = .medium
        case .high: verdict.statisticsReportFrequency = .high
        }
    }

    /// The same, on a verdict about a flow's data.
    private static func setRate(_ rate: ReportRate, on verdict: NEFilterDataVerdict) {
        switch rate {
        case .never: verdict.statisticsReportFrequency = .none
        case .low: verdict.statisticsReportFrequency = .low
        case .medium: verdict.statisticsReportFrequency = .medium
        case .high: verdict.statisticsReportFrequency = .high
        }
    }
}
