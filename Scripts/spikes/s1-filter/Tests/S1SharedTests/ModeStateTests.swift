// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// The data modes: their ten minutes on an injected clock, their scope, their plans, the fixed names they are set by,
/// and the numbers of the verdict that passes a chunk.
struct ModeStateTests {
    /// A moment on the injected clock, well away from both ends of it.
    static let start: UInt64 = 1_000_000_000_000
    static let lifetime = ModeState.lifetimeNs

    @Test func `a mode lasts ten minutes`() {
        #expect(Self.lifetime == 600_000_000_000)
    }

    @Test(arguments: [
        UInt64(0), 1, ModeStateTests.start, ModeStateTests.start + ModeStateTests.lifetime, UInt64.max,
    ])
    func `a new state, as after a restart, has no mode at any time`(now: UInt64) {
        let state = ModeState()
        #expect(state.current(now: now) == .off)
        #expect(state.remaining(now: now) == 0)
        #expect(state.accepted == 0)
    }

    @Test(arguments: DataMode.allCases.filter { $0 != .off })
    func `a mode is in force from when it is set for ten minutes, and at no other time`(mode: DataMode) {
        var state = ModeState()
        let accepted = state.set(mode, scope: .allFlows, now: Self.start)
        #expect(accepted)
        let set = ModeInForce(mode: mode, scope: .allFlows)
        // Each moment, and the time the mode has left then: none when it is not in force.
        let table: [(now: UInt64, left: UInt64)] = [
            (0, 0),
            (Self.start - 1, 0),
            (Self.start, Self.lifetime),
            (Self.start + 1, Self.lifetime - 1),
            (Self.start + Self.lifetime / 2, Self.lifetime / 2),
            (Self.start + Self.lifetime - 1, 1),
            (Self.start + Self.lifetime, 0),
            (Self.start + Self.lifetime + 1, 0),
            (Self.start + 100 * Self.lifetime, 0),
            (UInt64.max, 0),
        ]
        for row in table {
            #expect(state.current(now: row.now) == (row.left > 0 ? set : .off), "at \(row.now)")
            #expect(state.remaining(now: row.now) == row.left, "at \(row.now)")
        }
        #expect(state.accepted == 1)
    }

    @Test func `setting a mode again starts its ten minutes again, and off ends it at once`() {
        var state = ModeState()
        let first = state.set(.outbound256KiB, scope: .labPort, now: Self.start)
        let again = state.set(.both256KiB, scope: .labPort, now: Self.start + 60)
        #expect(first && again)
        #expect(state.current(now: Self.start + Self.lifetime) == ModeInForce(mode: .both256KiB, scope: .labPort))
        #expect(state.current(now: Self.start + 60 + Self.lifetime) == .off)
        let ended = state.set(.off, scope: .allFlows, now: Self.start + 120)
        #expect(ended)
        for now in [Self.start + 119, Self.start + 120, Self.start + 121, Self.start + Self.lifetime] {
            #expect(state.current(now: now) == .off, "at \(now)")
        }
        #expect(state.remaining(now: Self.start + 120) == 0)
        #expect(state.accepted == 3)
    }

    @Test func `a stop ends the mode, so that a start of the same provider keeps none of its time`() {
        var state = ModeState()
        let set = state.set(.both256KiB, scope: .allFlows, now: Self.start)
        #expect(set)
        state.end()
        for now in [Self.start, Self.start + 1, Self.start + Self.lifetime - 1, Self.start + Self.lifetime] {
            #expect(state.current(now: now) == .off, "at \(now)")
            #expect(state.remaining(now: now) == 0, "at \(now)")
        }
        // A stop is not a mode the host set.
        #expect(state.accepted == 1)
        // A mode set after the start lasts its own ten minutes.
        let again = state.set(.outbound16KiB, scope: .labPort, now: Self.start + 5)
        #expect(again)
        let later = ModeInForce(mode: .outbound16KiB, scope: .labPort)
        #expect(state.current(now: Self.start + 5 + Self.lifetime - 1) == later)
        #expect(state.current(now: Self.start + 5 + Self.lifetime) == .off)
    }

    @Test func `a mode whose ten minutes would pass the clock's end is refused, and changes nothing`() {
        var state = ModeState()
        let first = state.set(.outbound16KiB, scope: .labPort, now: Self.start)
        let late = state.set(.both256KiB, scope: .allFlows, now: UInt64.max - Self.lifetime + 1)
        let last = state.set(.both256KiB, scope: .allFlows, now: UInt64.max)
        #expect(first)
        #expect(!late)
        #expect(!last)
        #expect(state.current(now: Self.start + 1) == ModeInForce(mode: .outbound16KiB, scope: .labPort))
        #expect(state.accepted == 1)
        // The last moment from which ten minutes still fit is accepted.
        let fits = state.set(.outbound1MiB, scope: .labPort, now: UInt64.max - Self.lifetime)
        #expect(fits)
        #expect(state.current(now: UInt64.max - 1) == ModeInForce(mode: .outbound1MiB, scope: .labPort))
        #expect(state.current(now: UInt64.max) == .off)
    }

    @Test(arguments: PortClass.allCases)
    func `the lab-port scope takes the lab's port alone, and all flows every port`(port: PortClass) {
        #expect(DataScope.labPort.admits(port) == (port == .lab))
        #expect(DataScope.allFlows.admits(port))
    }

    @Test func `each mode asks for what question 13's row says, and no plan asks for nothing`() {
        let expected: [DataMode: PeekPlan?] = [
            .off: nil,
            .allowOutright: nil,
            .outbound16KiB: .outbound(.kib16),
            .outbound256KiB: .outbound(.kib256),
            .outbound1MiB: .outbound(.mib1),
            .both256KiB: .both(.kib256),
            .firstBytes: .firstOutboundChunk(.kib16),
            .statisticsLow: nil,
            .statisticsMedium: nil,
            .statisticsHigh: nil,
            .firstBytesStatistics: .firstOutboundChunk(.kib16),
            .firstBytesStatisticsAtStart: .firstOutboundChunk(.kib16),
        ]
        #expect(Set(expected.keys) == Set(DataMode.allCases))
        for mode in DataMode.allCases {
            #expect(mode.plan == expected[mode], "\(mode)")
            if let plan = mode.plan {
                #expect(DataDirection.allCases.contains { plan.peek($0) != nil }, "\(mode)")
            }
        }
        #expect(DataMode.both256KiB.plan?.peek(.inbound) == .kib256)
        #expect(DataMode.outbound1MiB.plan?.peek(.inbound) == nil)
    }

    /// What each plan asks a new flow's data verdict for, direction by direction: the two numbers
    /// `DataVerdicts.newFlow` hands the system for each, a peek or none. An exhaustive switch with no default.
    @Test func `each plan asks for its peek in the directions it watches, and for nothing in the others`() {
        let plans = PeekSize.allCases.flatMap { [PeekPlan.outbound($0), .both($0), .firstOutboundChunk($0)] }
        for plan in plans {
            switch plan {
            case let .outbound(size):
                #expect(plan.peek(.inbound) == nil && plan.peek(.outbound) == size, "\(plan)")
                #expect(!plan.firstChunkOnly, "\(plan)")
            case let .both(size):
                #expect(plan.peek(.inbound) == size && plan.peek(.outbound) == size, "\(plan)")
                #expect(!plan.firstChunkOnly, "\(plan)")
            case let .firstOutboundChunk(size):
                #expect(plan.peek(.inbound) == nil && plan.peek(.outbound) == size, "\(plan)")
                #expect(plan.firstChunkOnly, "\(plan)")
            }
        }
    }

    /// The modes that watch a flow's first outbound chunk: the first-bytes mode, and the two that also ask for
    /// statistics reports.
    static let firstBytesModes: Set<DataMode> = [.firstBytes, .firstBytesStatistics, .firstBytesStatisticsAtStart]

    @Test func `the first-bytes modes take TCP flows to port 443 and the lab's port, every other mode any flow`() {
        for mode in DataMode.allCases {
            for port in PortClass.allCases {
                for transport in Transport.allCases {
                    let firstBytes = transport == .tcp && (port == .https || port == .lab)
                    let wanted = Self.firstBytesModes.contains(mode) ? firstBytes : true
                    #expect(mode.admits(port: port, transport: transport) == wanted, "\(mode) \(port) \(transport)")
                }
            }
        }
        let first = PeekPlan.firstOutboundChunk(.kib16)
        // With the lab-port scope, the lab's TCP flows alone: the one answer to a held chunk is tried there first.
        let onLab = ModeInForce(mode: .firstBytes, scope: .labPort)
        // With all flows, those and every TCP flow to port 443.
        let onAll = ModeInForce(mode: .firstBytes, scope: .allFlows)
        for port in PortClass.allCases {
            for transport in Transport.allCases {
                let lab = port == .lab && transport == .tcp
                let https = port == .https && transport == .tcp
                let onLabPlan = onLab.plan(for: port, transport: transport)
                let onAllPlan = onAll.plan(for: port, transport: transport)
                #expect(onLabPlan == (lab ? first : nil), "\(port) \(transport)")
                #expect(onAllPlan == (lab || https ? first : nil), "\(port) \(transport)")
            }
        }
    }

    @Test func `the peek sizes are fixed, and none is more than 1 MiB`() {
        #expect(PeekSize.allCases.map(\.bytes) == [16384, 262_144, 1_048_576])
        #expect(PeekSize.largestBytes == 1_048_576)
        #expect(PeekSize.allCases.allSatisfy { $0.bytes > 0 && $0.bytes <= PeekSize.largestBytes })
    }

    @Test func `a new flow is asked for the mode's plan only in the mode's scope`() {
        for mode in DataMode.allCases {
            for scope in DataScope.allCases {
                for port in PortClass.allCases {
                    for transport in Transport.allCases {
                        let taken = scope.admits(port) && mode.admits(port: port, transport: transport)
                        let plan = ModeInForce(mode: mode, scope: scope).plan(for: port, transport: transport)
                        #expect(plan == (taken ? mode.plan : nil), "\(mode) \(scope) \(port) \(transport)")
                    }
                }
            }
        }
    }

    @Test func `a chunk is passed and the next asked for only while the mode watches every chunk of its direction`() {
        for mode in DataMode.allCases {
            for scope in DataScope.allCases {
                let inForce = ModeInForce(mode: mode, scope: scope)
                for direction in DataDirection.allCases {
                    // A flow the table did not keep is allowed with the rest of its data, whatever the mode.
                    #expect(inForce.step(direction, port: nil, transport: nil) == .allowRest(reporting: .never))
                    #expect(inForce.step(direction, port: .lab, transport: nil) == .allowRest(reporting: .never))
                    #expect(inForce.step(direction, port: nil, transport: .tcp) == .allowRest(reporting: .never))
                    for port in PortClass.allCases {
                        for transport in Transport.allCases {
                            let plan = inForce.plan(for: port, transport: transport)
                            // The first-bytes mode passes no chunk on: a flow's first is counted and its rest allowed
                            // before the mode is asked (FilterStateTests), and every other chunk is let go.
                            let size = plan?.firstChunkOnly == false ? plan?.peek(direction) : nil
                            let rate = scope.admits(port) ? StatisticsModesTests.asked(by: mode).withTheRest : .never
                            let wanted: DataStep = size.map { .passAll(peek: $0) } ?? .allowRest(reporting: rate)
                            let step = inForce.step(direction, port: port, transport: transport)
                            #expect(step == wanted, "\(mode) \(scope) \(direction) \(port) \(transport)")
                        }
                    }
                }
            }
        }
        #expect(ModeInForce.off.step(.outbound, port: .lab, transport: .tcp) == .allowRest(reporting: .never))
        let first = ModeInForce(mode: .firstBytes, scope: .allFlows)
        #expect(first.step(.outbound, port: .https, transport: .tcp) == .allowRest(reporting: .never))
    }

    @Test func `modes and scopes are set by their fixed names only`() {
        for mode in DataMode.allCases {
            #expect(DataMode.named(mode.rawValue) == mode)
        }
        for scope in DataScope.allCases {
            #expect(DataScope.named(scope.rawValue) == scope)
        }
        for text in ["", "OFF", "off ", " off", "both256kib", "outbound", "allflows", "lab", "0", "1"] {
            #expect(DataMode.named(text) == nil, "\(text)")
            #expect(DataScope.named(text) == nil, "\(text)")
        }
    }

    @Test(arguments: PeekSize.allCases)
    func `a chunk of every size is passed in full, and the next asked for is the fixed peek`(peek: PeekSize) {
        let sizes = [
            0, 1, 2, 1023, 1024, 16383, 16384, 16385, 262_143, 262_144, 262_145, 1_048_575, 1_048_576, 1_048_577,
            peek.bytes - 1, peek.bytes, peek.bytes + 1, 2 * peek.bytes, 4 << 20, Int(Int32.max),
        ]
        for count in sizes {
            let answer = ChunkAnswer(shown: count, peek: peek)
            #expect(answer.passing == count, "\(count) bytes shown")
            #expect(answer.seeing == peek.bytes)
            #expect(answer.seeing <= PeekSize.largestBytes)
        }
    }

    @Test func `the continuous clock does not go back`() {
        let first = continuousNanoseconds()
        let second = continuousNanoseconds()
        #expect(first > 0)
        #expect(second >= first)
    }
}
