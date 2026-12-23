// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Synchronization

/// A made-up channel: the group and the name it is listed under, what it says it counts in, where its counter stands,
/// and by how much the counter moves from one report to the next.
struct MadeUpChannel {
    var group = PowerFixtures.group
    var name: String
    var unit: String? = "mJ"
    var value: Int64 = 1_000_000
    var step: Int64 = 0
}

/// Made-up energy counters in place of `ReportLibrary`, which note everything asked of them: each group listed, each
/// name the source said it wants, the channels of each subscription, and how many reports were made.
///
/// They offer every channel of the group they are asked for, as the library would.
final class ScriptedReports: Sendable {
    struct Asked {
        var groups: [String] = []
        /// Every name offered that was wanted, when subscribing or in a report.
        var wanted: Set<String> = []
        /// The names in each subscription made, in the order of the list.
        var subscriptions: [[String]] = []
        var reports = 0

        /// Whether nothing at all was asked for.
        var isNothing: Bool {
            groups.isEmpty && wanted.isEmpty && subscriptions.isEmpty && reports == 0
        }
    }

    private struct State {
        var channels: [MadeUpChannel]
        var refusal: ReportFailure?
        var makesReports = true
        /// The names that each subscription's first report lacks.
        var late: Set<String> = []
        var stuck: StuckRead?
        var asked = Asked()
        /// How many subscriptions are still held by someone.
        var held = 0
    }

    /// Goes with a subscription, and is gone when nobody can read it any more.
    private final class Lease: Sendable {
        let reports: ScriptedReports
        private let hasReported = Mutex(false)

        /// Whether the report being made is the subscription's first.
        func isFirstReport() -> Bool {
            hasReported.withLock { had in
                defer { had = true }
                return !had
            }
        }

        init(of reports: ScriptedReports) {
            self.reports = reports
            reports.state.withLock { $0.held += 1 }
        }

        deinit {
            reports.state.withLock { $0.held -= 1 }
        }
    }

    private let state: Mutex<State>

    /// Has these channels and no other.
    init(_ channels: [MadeUpChannel]) {
        state = Mutex(State(channels: channels))
    }

    /// Everything asked for so far.
    var asked: Asked {
        state.withLock { $0.asked }
    }

    /// How many subscriptions are held.
    var held: Int {
        state.withLock { $0.held }
    }

    /// Returns once this many subscriptions are held, or when the test is cancelled because its time is up. A call can
    /// hold its subscription for a moment after it has answered.
    func untilHeld(_ subscriptions: Int) async {
        while !Task.isCancelled, held != subscriptions {
            await Task.yield()
        }
    }

    /// Has these channels and no other from now on, in the subscriptions made before too.
    func replace(with channels: [MadeUpChannel]) {
        state.withLock { $0.channels = channels }
    }

    /// Changes every channel of this name.
    func change(_ name: String, _ body: (inout MadeUpChannel) -> Void) {
        state.withLock { state in
            for index in state.channels.indices where state.channels[index].name == name {
                body(&state.channels[index])
            }
        }
    }

    /// Refuses every subscription from now on, or none.
    func refuse(_ refusal: ReportFailure?) {
        state.withLock { $0.refusal = refusal }
    }

    /// Makes reports from now on, or none.
    func setMakesReports(_ makes: Bool) {
        state.withLock { $0.makesReports = makes }
    }

    /// Leaves channels of these names out of the first report of every subscription, though they are in it.
    func leaveOutOfFirstReports(_ names: Set<String>) {
        state.withLock { $0.late = names }
    }

    /// Makes every report from now on wait for `stuck` first, or none.
    func hold(on stuck: StuckRead?) {
        state.withLock { $0.stuck = stuck }
    }

    /// The library as a source sees it.
    var subscribe: ReportLibrary.Opener {
        { [self] group, isWanted throws(ReportFailure) in
            let (channels, refusal) = state.withLock { state in
                state.asked.groups.append(group)
                return (state.channels, state.refusal)
            }
            if let refusal {
                throw refusal
            }
            let names = channels.filter { $0.group == group && isWanted($0.name) }.map(\.name)
            guard !names.isEmpty else { throw .noChannels }
            state.withLock { state in
                state.asked.wanted.formUnion(names)
                state.asked.subscriptions.append(names)
            }
            let lease = Lease(of: self)
            return {
                let late = lease.isFirstReport() ? lease.reports.state.withLock { $0.late } : []
                return lease.reports.report(group, of: Set(names).subtracting(late), isWanted)
            }
        }
    }

    /// Every counter in the subscription that is still there, after one more step.
    private func report(
        _ group: String, of names: Set<String>, _ isWanted: ReportLibrary.Choice
    ) -> [ReportedChannel]? {
        state.withLock { $0.stuck }?.block()
        let channels = state.withLock { state -> [MadeUpChannel]? in
            state.asked.reports += 1
            guard state.makesReports else { return nil }
            for index in state.channels.indices {
                state.channels[index].value += state.channels[index].step
            }
            return state.channels.filter { $0.group == group && names.contains($0.name) }
        }
        guard let given = channels?.filter({ isWanted($0.name) }) else { return nil }
        state.withLock { $0.asked.wanted.formUnion(given.map(\.name)) }
        return given.map { ReportedChannel(name: $0.name, unit: $0.unit, value: $0.value) }
    }
}

/// Made-up counters in the shape spike S2 recorded: the names of the channels, and what they count in. No value comes
/// from a real Mac.
enum PowerFixtures {
    static let group = "Energy Model"

    /// Counters that move by 50 J, 5 J and 10 J from one report to the next: 10 W, 1 W and 2 W over five seconds.
    static let cpu = [MadeUpChannel(name: "CPU Energy", step: 50000)]
    static let neural = [
        MadeUpChannel(name: "ANE0", step: 4000), MadeUpChannel(name: "ANE1", unit: "uJ", step: 1_000_000),
    ]
    static let memory = [
        MadeUpChannel(name: "DRAM0", step: 6000), MadeUpChannel(name: "DRAM1", unit: "nJ", step: 4_000_000_000),
    ]

    /// Channels nothing may read: other parts of the same group, the GPU's two among them, names close to one the
    /// project knows, and channels of another group, two of which go by a name it knows.
    static let others = [
        "GPU Energy", "GPU0", "PCPU", "MCPU0", "MCPU1", "PCPU0", "AMCC", "DCS", "CPU Energy 2", "CPU Energy ",
        "cpu energy", "ANE", "ANE ", "ANE-1", "ANE0 spare", "ANE100", "ANE١", "DRAM", "DRAM0_1", "xDRAM0", "",
    ].map { MadeUpChannel(name: $0, step: 7000) } + ["CPU Energy", "DRAM0", "Made-up device"].map {
        MadeUpChannel(group: "Made-up Group", name: $0, step: 7000)
    }

    /// Every channel of the made-up Mac.
    static let all = others + cpu + neural + memory

    typealias Way = @Sendable ([MadeUpChannel]) -> [MadeUpChannel]

    /// How a part's counters can be: as they are, missing, at zero, standing still, moving by more than any part can
    /// use, and counting in no unit the project knows.
    private static let ways: [Way] = [
        { $0 },
        { _ in [] },
        changed { ($0.value, $0.step) = (0, 0) },
        changed { $0.step = 0 },
        changed { ($0.unit, $0.step) = ("mJ", 5_000_000_000) },
        changed { $0.unit = "W" },
    ]

    /// Rarer ways: going backwards, moving by next to nothing, without a unit, below zero, and listed twice.
    private static let rarerWays: [Way] = [
        changed { $0.step = -1 },
        changed { ($0.unit, $0.step) = ("nJ", 1) },
        changed { $0.unit = nil },
        changed { ($0.value, $0.step) = (-5, 0) },
        { $0 + $0 },
    ]

    /// Every state a source can meet, always beside the channels nothing may read: the parts in each of the first ways,
    /// in every combination; one part, or all three, in each of the rarer ones; and no channel at all. A source may ask
    /// for something only because something else is missing or odd, so a test that notes what is asked for goes through
    /// all of these.
    static let everyState: [[MadeUpChannel]] = {
        let parts = [cpu, neural, memory]
        let combined = parts.reduce([others]) { states, part in
            states.flatMap { state in ways.map { state + $0(part) } }
        }
        let rarer = rarerWays.flatMap { way in
            parts.indices.map { odd in others + parts.indices.flatMap { $0 == odd ? way(parts[$0]) : parts[$0] } }
                + [others + parts.flatMap(way)]
        }
        return combined + rarer + [[]]
    }()

    private static func changed(_ body: @escaping @Sendable (inout MadeUpChannel) -> Void) -> Way {
        { channels in
            channels.map { channel in
                var changed = channel
                body(&changed)
                return changed
            }
        }
    }
}
