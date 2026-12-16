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
    /// allowed.
    static func chunk(_ shown: Int, _ step: DataStep) -> NEFilterDataVerdict {
        switch step {
        case let .passAll(peek):
            let answer = ChunkAnswer(shown: shown, peek: peek)
            return NEFilterDataVerdict(passBytes: answer.passing, peekBytes: answer.seeing)
        case .allowRest:
            return allowRest()
        }
    }

    /// Allows the rest of the flow, and watches it no more: the complete callbacks' verdict, and the one that stops
    /// watching.
    static func allowRest() -> NEFilterDataVerdict {
        .allow()
    }
}
