// SPDX-License-Identifier: Apache-2.0

import Darwin

// The data modes of part 2 (rulings Dt3, D4 and L-4): which new flows the filter asks to see the data of, how much of
// it at a time, and for how long. The host sets a mode over XPC, by fixed names only. A mode lasts ten minutes on the
// continuous clock, which counts time asleep, and is never in force outside them; then the filter asks for no data
// again. It is held in memory only, so a filter that starts again starts with no mode, and the filter's start and its
// stop both end it, so that a stop and a start of the same provider keep none of its time either.
//
// Whatever the mode, a verdict that answers a chunk of data passes every byte the filter was shown (`ChunkAnswer`), or
// allows the rest of the flow. Whether the system waits for a whole peek before it shows the filter a chunk, and so
// whether a large peek holds up a flow that waits for a reply, is not documented (**Verify**, Dt1): hence the lab port
// first, and the ten minutes.

/// What the filter asks to see of a new flow's data: the rows of question 13 that the filter can be in (ruling Dt3).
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

    /// What a new flow in this mode asks the system to show the filter, or `nil` when it asks for nothing.
    var plan: PeekPlan? {
        switch self {
        case .off, .allowOutright: nil
        case .outbound16KiB: .outbound(.kib16)
        case .outbound256KiB: .outbound(.kib256)
        case .outbound1MiB: .outbound(.mib1)
        case .both256KiB: .both(.kib256)
        case .firstBytes: .firstOutboundChunk(.kib16)
        }
    }

    /// Whether the mode watches a flow of this port class and transport, within its scope: the first-bytes mode only
    /// TCP flows to port 443 or to the lab's port; every other mode any flow its scope takes.
    func admits(port: PortClass, transport: Transport) -> Bool {
        switch self {
        case .firstBytes: transport == .tcp && (port == .https || port == .lab)
        case .off, .allowOutright, .outbound16KiB, .outbound256KiB, .outbound1MiB, .both256KiB: true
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

    /// The answer to a chunk of a flow's data in one direction: every byte passed and the next ones asked for, while
    /// this mode watches every chunk of that direction of flows of the port's class and the transport; otherwise the
    /// rest of the flow allowed. The first-bytes mode watches no chunk past a flow's first, which the filter counts and
    /// answers before it asks this (`FilterState.recordData`), so it allows the rest of every flow. `port` and
    /// `transport` are `nil` when the filter does not know the flow (its table did not keep it), and then the rest is
    /// allowed.
    func step(_ direction: DataDirection, port: PortClass?, transport: Transport?) -> DataStep {
        guard let port, let transport, let plan = plan(for: port, transport: transport), !plan.firstChunkOnly,
              let size = plan.peek(direction)
        else {
            return .allowRest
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
