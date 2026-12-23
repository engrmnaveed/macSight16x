// SPDX-License-Identifier: Apache-2.0

// The spike's filter is watch-only by construction. A build without the condition below stops here, so no build of
// these sources can exist that was not made watch-only. Scripts/check-watch-only fails if this guard is missing, and
// if any source in this folder names a verdict that can stop a flow.
#if !SIGHT_WATCH_ONLY
    #error("Spike S1's filter is watch-only: build it with SIGHT_WATCH_ONLY in SWIFT_ACTIVE_COMPILATION_CONDITIONS.")
#endif

/// The only verdicts the spike's filter can give a new flow. There are two, and both let the flow go. Each carries how
/// often the system is asked to report the flow while it is open (`ReportRate`): `never`, except in a statistics mode.
enum WatchVerdict: Sendable, Equatable {
    /// Let the flow go, and report it when it closes.
    case allow(reporting: ReportRate)
    /// Let the flow go, report it when it closes, and watch its data as the plan says (ruling D3; a data mode). The one
    /// helper, Filter/DataVerdicts.swift, asks the system to show the filter the plan's bytes, answers each chunk with
    /// every byte passed (`ChunkAnswer`) or the rest of the flow allowed (`DataStep`), and builds no other verdict.
    case watchData(PeekPlan, reporting: ReportRate)
}

/// How the spike's filter decides: it does not. Whatever a flow is, the answer is to let it go; a data mode in force
/// only adds watching its data, or reports of it while it is open.
enum WatchRule {
    /// The verdict for a new flow in the mode in force. A pure function of the two: the facts are taken so that the
    /// mode and its scope can see the flow's port and transport, and so that a test can show that no fact makes the
    /// answer anything but a way to let the flow go.
    static func verdict(for flow: NewFlow, in mode: ModeInForce) -> WatchVerdict {
        let rate = mode.newFlowRate(for: flow.port)
        guard let plan = mode.plan(for: flow.port, transport: flow.transport) else {
            return .allow(reporting: rate)
        }
        return .watchData(plan, reporting: rate)
    }
}

/// The filter's answer to a chunk of a flow's data, in a data mode (`ModeInForce.step`). Both answers let every byte
/// go.
enum DataStep: Sendable, Equatable {
    /// Pass every byte shown, and show the filter the next `peek` bytes.
    case passAll(peek: PeekSize)
    /// Allow the rest of the flow, and watch it no more: the answer of the complete callbacks, of a chunk that the
    /// mode in force no longer watches, and of the first outbound chunk of a flow watched for that chunk alone. It
    /// carries how often the system is asked to report the flow from then on (`ModeInForce.restRate`).
    case allowRest(reporting: ReportRate)

    /// How often the answer asks the system to report the flow. One that passes a chunk and goes on watching asks for
    /// nothing: no mode does both.
    var rate: ReportRate {
        switch self {
        case .passAll: .never
        case let .allowRest(rate): rate
        }
    }
}

/// The two numbers of a verdict that passes a chunk of data: every byte the filter was shown passes, and then it is
/// shown the next `seeing` bytes, a fixed size of at most 1 MiB (`PeekSize`). Filter/DataVerdicts.swift hands these
/// two numbers to the system, and nothing else.
struct ChunkAnswer: Sendable, Equatable {
    /// The bytes that pass: all of those shown.
    let passing: Int
    /// The bytes the filter is shown next.
    let seeing: Int

    /// The answer to a chunk of `count` bytes, with the next `peek` asked for.
    init(shown count: Int, peek: PeekSize) {
        passing = count
        seeing = peek.bytes
    }
}
