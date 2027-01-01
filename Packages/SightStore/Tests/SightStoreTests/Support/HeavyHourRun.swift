// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

extension HeavyHour {
    /// The same streams go through their audits before the clock starts. The audits remember ended identifiers.
    func audit() {
        for span in [0 ... Self.restart.lowerBound, Self.restart.upperBound ... 3600] {
            var sessions = SessionStreamAudit()
            var connections = Self.sources.map { ConnectionStreamAudit(capabilities: $0) }
            for second in looks where span.contains(second) {
                for event in feed(at: second) {
                    sessions.check(event)
                }
                for (source, event) in stream(at: second) {
                    connections[source == .sampling ? 0 : 1].check(event)
                }
            }
            _ = sessions.finish()
            #expect(sessions.violations.isEmpty)
            for var audit in connections {
                _ = audit.finish()
                #expect(audit.violations.isEmpty)
            }
        }
    }

    private func opening(_ second: Int) -> Bool {
        second == 0 || second == Self.restart.upperBound
    }

    private func gap(at second: Int) -> ObservationGap? {
        guard !opening(second), let pause = Self.breaks.first(where: { $0.span.upperBound == second }) else {
            return nil
        }
        return ObservationGap(
            from: StoreBench.streamTime(Double(pause.span.lowerBound)),
            to: StoreBench.streamTime(Double(second)), reason: pause.reason
        )
    }

    func feed(at second: Int) -> [SessionEvent] {
        let time = StoreBench.streamTime(Double(second))
        if opening(second) {
            let sessions = programs.compactMap { $0.session(at: second) } + [Self.otherLogin(at: second)]
            return sessions.map { .opened($0, at: time) } + [.resynchronized]
        }
        if second == 10 {
            var session = programs[41].session(at: 0)!
            session.rootProgram = programs[41].made.rootProgram
            return [.changed(session, at: time)]
        }
        if let gap = gap(at: second), gap.reason != .subscriberFellBehind {
            return [.gap(gap)]
        }
        return []
    }

    func stream(at second: Int) -> [(ConnectionProviderID, ConnectionEvent)] {
        let looked = ConnectionEvent.lookedAt(StoreBench.streamTime(Double(second)))
        if opening(second) {
            return [(.sampling, looked), (.sampling, .resynchronized), (.contentFilter, .resynchronized)]
        }
        var result: [(ConnectionProviderID, ConnectionEvent)] = []
        if let gap = gap(at: second) {
            if gap.reason == .subscriberFellBehind {
                return [(.sampling, .gap(gap)), (.sampling, looked), (.sampling, .resynchronized)]
            }
            result = [(.sampling, .gap(gap)), (.contentFilter, .gap(gap))]
        }
        for event in events[second] ?? [] {
            switch event {
            case let .appeared(record), let .ended(record): result.append((record.source, event))
            default: Issue.record("Unexpected event in the list of starts and ends")
            }
        }
        return result + [(.sampling, looked)]
    }
}

/// One start. As in StoreBench, the real pipeline's core takes the streams and every step goes to the store.
/// The clock here can sleep through a poll, and the seam can say a session may have been lost.
struct HeavyHourRun {
    let hour: HeavyHour
    let store: FlowStore
    let programs: [ProcessKey: HeavyHour.Program]
    var core: FlowCore
    private var now: Duration

    init(_ hour: HeavyHour, _ store: FlowStore, at start: Int) {
        self.hour = hour
        self.store = store
        programs = Dictionary(uniqueKeysWithValues: hour.programs.map { ($0.made.key, $0) })
        now = .seconds(start)
        core = FlowCore(
            sources: HeavyHour.sources.map(\.provider), sessions: .sampling, personUserID: 501,
            browsers: PipelineProgram.browsers, agents: .none,
            at: FlowMoment(elapsed: now, store: Made.time(Double(start)))
        )
    }

    private var seconds: Double {
        now / .seconds(1)
    }

    private var moment: FlowMoment {
        FlowMoment(elapsed: now, store: Made.time(seconds))
    }

    mutating func start() async throws {
        try await write()
        let time = StoreBench.streamTime(seconds)
        core.subscribedToSessions(streamTime: time, at: moment)
        for source in HeavyHour.sources {
            core.subscribed(to: source.provider, source, streamTime: time, at: moment)
        }
    }

    mutating func look(at second: Int) async throws {
        let target = Duration.seconds(second)
        while second != HeavyHour.sleep.upperBound, core.nextDue < target {
            try #require(core.nextDue > now)
            now = core.nextDue
            try await tick()
        }
        now = target
        if second == HeavyHour.change {
            try hour.searchFiles(at: store.database.url, .beforeChange)
            core.use(PipelineAfternoon.longerList)
        }
        for event in hour.feed(at: second) {
            try #require(core.canReadSessions)
            core.take(event, at: moment)
        }
        for (source, event) in hour.stream(at: second) {
            try #require(core.canRead(source))
            core.take(event, from: source, at: moment)
        }
        try await tick()
    }

    private mutating func tick() async throws {
        core.settle(at: moment)
        while let key = core.takeAsk(at: moment) {
            core.take(programs[key]!.answer(at: seconds), of: key, at: moment)
        }
        let status = FlowSourceStatus(
            state: .looking, processesOverLimit: .known(0), watchLimited: nil, lookLimited: nil
        )
        let polled = core.takePoll()
        for var source in HeavyHour.sources where polled.contains(source.provider) {
            if source.provider == .sampling, HeavyHour.watched.contains(Int(seconds)) {
                source.interval = .seconds(1)
            }
            core.take(source, status, from: source.provider, at: moment)
        }
        try #require(core.waiting.count <= 4096 && core.queue.items.count <= 16384)
        try #require(core.sources.allSatisfy { core.open.count(of: $0) <= 8190 })
        try await write()
    }

    private mutating func write() async throws {
        while let step = core.nextStep(at: moment) {
            var result = FlowStepResult.done
            switch step {
            case let .scrub(list):
                let scrub = try await store.scrubFarEnds(of: list)
                if list == PipelineAfternoon.longerList {
                    #expect(scrub.connections > 0 && scrub.compaction == .done)
                    try hour.searchFiles(at: store.database.url, .rebuilt)
                }
            case .readLeftovers: result = try await .leftovers(store.leftOpen())
            case let .openRun(_, run): result = try await .opened(store.openRun(run))
            case let .write(batch):
                try hour.check(batch, afterChange: seconds >= Double(HeavyHour.change))
                try await store.write(batch)
            }
            core.finish(step, result, at: moment)
        }
    }

    mutating func stop() async throws {
        core.quit(at: moment)
        try await write()
        let counts = core.counts
        #expect(counts.recordsRefused == 0 && counts.changesRefused == 0 && counts.writesFailed == 0)
        #expect(counts.farEndsChanged == 0 && store.farEndsLeftOut == 0)
        #expect(counts.farEndsNotKept.lost == counts.farEndsNotKept.sessionMayBeLost)
        #expect(core.queue.items.isEmpty && core.waiting.isEmpty)
    }
}
