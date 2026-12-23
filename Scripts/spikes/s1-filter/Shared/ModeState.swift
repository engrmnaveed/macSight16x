// SPDX-License-Identifier: Apache-2.0

import Darwin

// The data modes of part 2 (rulings Dt3, D4 and L-4): which new flows the filter asks to see the data of, how much of
// it at a time, which it asks to be told of while they are open and how often (piece E3), and for how long. The host
// sets a mode over XPC, by fixed names only. A mode lasts ten minutes on the continuous clock, which counts time
// asleep, and is never in force outside them; then the filter asks for no data and no such reports again. It is held in
// memory only, so a filter that starts again starts with no mode, and the filter's start and its stop both end it, so
// that a stop and a start of the same provider keep none of its time either.
//
// What was asked with a verdict given while a mode was in force stays asked: nothing here takes it back, so a flow may
// go on being reported after the mode has ended, for as long as it is open (**Verify**, on the test Mac).
//
// Whatever the mode, a verdict that answers a chunk of data passes every byte the filter was shown (`ChunkAnswer`), or
// allows the rest of the flow. Whether the system waits for a whole peek before it shows the filter a chunk, and so
// whether a large peek holds up a flow that waits for a reply, is not documented (**Verify**, Dt1): hence the lab port
// first, and the ten minutes.

/// What the filter asks to see of a new flow's data, and how often it asks to be told of the flow while it is open: the
/// rows of question 13 that the filter can be in (ruling Dt3), and the statistics modes.
enum DataMode: String, ReportEnum {
    /// No data mode: every flow is allowed outright, and the filter asks for none of its data. The filter starts in
    /// it, and is back in it when a mode ends.
    case off
    /// Question 13's row "allow outright": every flow allowed outright, as with `off`, but set as a mode for ten
    /// minutes like the others, so that a snapshot taken during the row says that the row was in force. Question 13's
    /// row "off" is the filter turned off (rung 1 or 2), which no mode can be.
    case allowOutright
    /// Each new flow's outbound data, 16 KiB at a time.
    case outbound16KiB
    /// Each new flow's outbound data, 256 KiB at a time.
    case outbound256KiB
    /// Each new flow's outbound data, 1 MiB at a time.
    case outbound1MiB
    /// Each new flow's data in both directions, 256 KiB at a time.
    case both256KiB
    /// The first-bytes mode (piece E2; ruling Dt2): each new TCP flow to port 443 or to the lab's port, within the
    /// scope, shows the filter its first outbound chunk, up to 16 KiB, which is counted by its length and three of its
    /// bytes (`FirstChunk`) and passed with the rest of the flow. No other flow is watched, and no other chunk. With
    /// the `labPort` scope it watches the lab's TCP flows alone, so that its one answer to a held chunk, allowing the
    /// rest of the flow, is tried there first (ruling D4); with `allFlows`, those and every TCP flow to port 443.
    case firstBytes
    /// The statistics modes (piece E3): each new flow allowed outright, as with `off`, and the system asked to report
    /// how many bytes it has carried while it is still open, about every five seconds.
    case statisticsLow
    /// The same, about every second.
    case statisticsMedium
    /// The same, about twice a second.
    case statisticsHigh
    /// What the product would run (piece E3): every flow of the scope asked to be reported about every second, and
    /// those the first-bytes mode takes shown to the filter as that mode has it. The system is asked twice: with the
    /// new flow's verdict, and again with the answer that allows the rest of a flow, since nothing documented says
    /// whether the first outlasts a flow's data being watched (**Verify**, on the test Mac).
    case firstBytesStatistics
    /// The same, asked with the new flow's verdict alone: what the reports of a flow whose first chunk was watched do
    /// then says which of the two verdicts must ask.
    case firstBytesStatisticsAtStart

    /// What a new flow in this mode asks the system to show the filter, or `nil` when it asks for nothing.
    var plan: PeekPlan? {
        switch self {
        case .off, .allowOutright, .statisticsLow, .statisticsMedium, .statisticsHigh: nil
        case .outbound16KiB: .outbound(.kib16)
        case .outbound256KiB: .outbound(.kib256)
        case .outbound1MiB: .outbound(.mib1)
        case .both256KiB: .both(.kib256)
        case .firstBytes, .firstBytesStatistics, .firstBytesStatisticsAtStart: .firstOutboundChunk(.kib16)
        }
    }

    /// Whether the mode's plan, when it has one, takes a flow of this port class and transport, within its scope: the
    /// three modes that watch a flow's first chunk take only TCP flows to port 443 or to the lab's port; every other
    /// mode any flow its scope takes. The rates below ask nothing of this: they are for every flow of the scope.
    func admits(port: PortClass, transport: Transport) -> Bool {
        switch self {
        case .firstBytes, .firstBytesStatistics, .firstBytesStatisticsAtStart:
            transport == .tcp && (port == .https || port == .lab)
        case .off, .allowOutright, .outbound16KiB, .outbound256KiB, .outbound1MiB, .both256KiB, .statisticsLow,
             .statisticsMedium, .statisticsHigh:
            true
        }
    }

    /// How often the system is asked, with a new flow's verdict, to report the flow while it is open.
    var newFlowRate: ReportRate {
        switch self {
        case .off, .allowOutright, .outbound16KiB, .outbound256KiB, .outbound1MiB, .both256KiB, .firstBytes: .never
        case .statisticsLow: .low
        case .statisticsMedium, .firstBytesStatistics, .firstBytesStatisticsAtStart: .medium
        case .statisticsHigh: .high
        }
    }

    /// How often it is asked with the answer that allows the rest of a flow whose data was watched. A flow allowed
    /// outright has no such answer.
    var restRate: ReportRate {
        switch self {
        case .firstBytesStatistics: .medium
        case .off, .allowOutright, .outbound16KiB, .outbound256KiB, .outbound1MiB, .both256KiB, .firstBytes,
             .statisticsLow, .statisticsMedium, .statisticsHigh, .firstBytesStatisticsAtStart: .never
        }
    }

    /// The mode of that name, if it is one of the fixed names. Text that is not one is refused, never kept.
    static func named(_ name: String) -> DataMode? {
        allCases.first { $0.rawValue == name }
    }
}

/// Which new flows a mode applies to (ruling D4: the lab port first, then all flows).
enum DataScope: String, ReportEnum {
    /// Only flows whose remote port is the lab tool's (`LabFixed.port`, 47101, `PortClass.lab`), whatever made them:
    /// on the lab's loopback runs, the lab client's side, never the lab server's, whose remote port is the client's.
    case labPort
    /// Every new flow.
    case allFlows

    /// Whether a flow to a port of this class is in the scope.
    func admits(_ port: PortClass) -> Bool {
        switch self {
        case .labPort: port == .lab
        case .allFlows: true
        }
    }

    /// The scope of that name, if it is one of the fixed names. Text that is not one is refused, never kept.
    static func named(_ name: String) -> DataScope? {
        allCases.first { $0.rawValue == name }
    }
}

/// How many bytes the filter asks to see at a time: one of three fixed sizes, the largest 1 MiB.
enum PeekSize: Sendable, Equatable, CaseIterable {
    case kib16, kib256, mib1

    /// The largest size there is, in bytes.
    static let largestBytes = 1 << 20

    /// The size in bytes.
    var bytes: Int {
        switch self {
        case .kib16: 16 << 10
        case .kib256: 256 << 10
        case .mib1: 1 << 20
        }
    }
}

/// How often the system is asked to report a flow while it is open (piece E3): never, or at one of the system's three
/// rates. A pure value: only Filter/DataVerdicts.swift turns it into the system's own, on every verdict it gives,
/// `never` included. The system calls its rates approximate, and nothing says when it reports a flow that is idle.
enum ReportRate: Sendable, Equatable, CaseIterable {
    /// Not at all: a flow is reported when it closes, and no sooner.
    case never
    /// About every five seconds.
    case low
    /// About every second.
    case medium
    /// About every half second.
    case high
}

/// A direction of a flow's data.
enum DataDirection: Sendable, Equatable, CaseIterable {
    case inbound, outbound
}

/// What a new flow in a data mode asks the system to show the filter. A plan always watches at least one direction:
/// a mode that asks for nothing has no plan.
enum PeekPlan: Sendable, Equatable {
    /// The outbound data alone, this much at a time.
    case outbound(PeekSize)
    /// Both directions, this much at a time in each.
    case both(PeekSize)
    /// The first outbound chunk alone, of at most this many bytes: it is counted (`FirstChunk`) and answered by
    /// allowing the rest of the flow, so no later chunk is shown.
    case firstOutboundChunk(PeekSize)

    /// How much the filter is shown at first in a direction, or `nil` when the plan does not watch that direction. A
    /// new flow's data verdict asks for these (`DataVerdicts.newFlow`).
    func peek(_ direction: DataDirection) -> PeekSize? {
        switch (self, direction) {
        case let (.outbound(size), .outbound): size
        case (.outbound, .inbound): nil
        case let (.both(size), _): size
        case let (.firstOutboundChunk(size), .outbound): size
        case (.firstOutboundChunk, .inbound): nil
        }
    }

    /// Whether the plan watches its flow's first outbound chunk and nothing after it.
    var firstChunkOnly: Bool {
        switch self {
        case .firstOutboundChunk: true
        case .outbound, .both: false
        }
    }
}

/// A data mode and the flows it applies to.
struct ModeInForce: Sendable, Equatable {
    var mode: DataMode
    var scope: DataScope

    /// No data mode.
    static let off = ModeInForce(mode: .off, scope: .labPort)

    /// What a new flow to a port of this class, over this transport, is asked for: the mode's plan, when it has one,
    /// the scope takes the port and the mode takes the flow (`DataMode.admits`); otherwise `nil`, and the flow is
    /// allowed outright.
    func plan(for port: PortClass, transport: Transport) -> PeekPlan? {
        guard let plan = mode.plan, scope.admits(port), mode.admits(port: port, transport: transport) else {
            return nil
        }
        return plan
    }

    /// How often the system is asked, with a new flow's verdict, to report a flow to a port of this class while it is
    /// open: the mode's rate for every flow of the scope, whatever its transport, watched or not.
    func newFlowRate(for port: PortClass) -> ReportRate {
        scope.admits(port) ? mode.newFlowRate : .never
    }

    /// How often it is asked with the answer that allows the rest of a flow to a port of this class; never for a flow
    /// whose port the filter does not know (`nil`: its table did not keep it).
    func restRate(for port: PortClass?) -> ReportRate {
        guard let port, scope.admits(port) else {
            return .never
        }
        return mode.restRate
    }

    /// The answer to a chunk of a flow's data in one direction: every byte passed and the next ones asked for, while
    /// this mode watches every chunk of that direction of flows of the port's class and the transport; otherwise the
    /// rest of the flow allowed, with the mode's rate for it. The modes that watch a flow's first chunk watch none past
    /// it, and the filter counts and answers that one before it asks this (`FilterState.recordData`), so they allow the
    /// rest of every flow. `port` and `transport` are `nil` when the filter does not know the flow (its table did not
    /// keep it), and then the rest is allowed, with no report asked for.
    func step(_ direction: DataDirection, port: PortClass?, transport: Transport?) -> DataStep {
        guard let port, let transport else {
            return .allowRest(reporting: .never)
        }
        guard let plan = plan(for: port, transport: transport), !plan.firstChunkOnly, let size = plan.peek(direction)
        else {
            return .allowRest(reporting: restRate(for: port))
        }
        return .passAll(peek: size)
    }
}

/// The mode the host set, and the ten minutes it lasts, on the continuous clock (`continuousNanoseconds()`). Held in
/// memory only, behind a lock of its own (`FilterCore`); a new state has no mode.
struct ModeState: Sendable {
    /// How long a mode lasts, in nanoseconds: ten minutes (ruling L-4).
    static let lifetimeNs: UInt64 = 10 * 60 * 1_000_000_000

    /// The mode set last, `off` until one is.
    private var requested = ModeInForce.off
    /// When it was set and when it ends, on the continuous clock. It is in force from the first, up to but not
    /// including the second, and at no other time: never before it was set, and never longer than ten minutes.
    private var startNs: UInt64 = 0
    private var endNs: UInt64 = 0
    /// Modes the host set since the filter started, `off` included.
    private(set) var accepted: UInt64 = 0

    init() {}

    /// Sets `mode` for `scope`, from `now` for ten minutes; `off` ends any mode now. Gives `false`, and changes
    /// nothing, when ten minutes from `now` would be past the clock's largest value.
    mutating func set(_ mode: DataMode, scope: DataScope, now: UInt64) -> Bool {
        let (end, overflow) = now.addingReportingOverflow(Self.lifetimeNs)
        guard !overflow else {
            return false
        }
        requested = ModeInForce(mode: mode, scope: scope)
        startNs = now
        endNs = mode == .off ? now : end
        accepted &+= 1
        return true
    }

    /// Ends any mode now, without counting it as a mode set: the filter's start and its stop (`startFilter`,
    /// `stopFilter`) call it, so that a stop and a start of the same provider keep none of a mode's time, and a mode
    /// set on a stopped provider by a host connected before the stop does not outlive the start.
    mutating func end() {
        requested = .off
        startNs = 0
        endNs = 0
    }

    /// The mode in force at `now`: the one set, from when it was set until ten minutes later, and `off` at any other
    /// time. A pure function of the state and `now`.
    func current(now: UInt64) -> ModeInForce {
        startNs <= now && now < endNs ? requested : .off
    }

    /// The nanoseconds that the mode in force at `now` has left, zero when none is.
    func remaining(now: UInt64) -> UInt64 {
        startNs <= now && now < endNs ? endNs - now : 0
    }
}

/// Nanoseconds on the continuous clock, which counts time asleep (`CLOCK_MONOTONIC_RAW`): the clock a mode's ten
/// minutes run on. Reads no memory but the clock's.
@inline(__always)
func continuousNanoseconds() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
}
