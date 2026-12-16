// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// A made-up process world fed to a seam, with readers whose streams are audited as they read.
struct SeamDriver {
    var world = EngineWorld()
    var seam: SessionSeam<AgentMatcher>
    var applied = 0
    var audits: [UInt64: SessionStreamAudit] = [:]

    init(limits: SessionEngineLimits = SessionEngineLimits(), bufferLimit: Int = ProviderStream.bufferLimit) {
        seam = SessionSeam(engine: Engine.fixture(limits: limits, opened: false), bufferLimit: bufferLimit)
        seam.apply(.resynchronized)
    }

    /// Adds a reader.
    mutating func subscribe(_ id: UInt64, limit: Int? = nil) {
        seam.subscribe(id, limit: limit)
        audits[id] = SessionStreamAudit()
    }

    /// Gives the seam every event of the world it has not had, and settles: the stream went quiet.
    mutating func run(settling: Bool = true) {
        for event in world.events[applied...] {
            seam.apply(event)
        }
        applied = world.events.count
        if settling {
            seam.settle()
        }
    }

    /// Gives the seam one event of the provider's own, outside the world.
    mutating func send(_ event: ProcessEvent) {
        seam.apply(event)
    }

    /// Everything a reader has to take now, audited.
    mutating func read(_ id: UInt64) -> [SessionEvent] {
        var events: [SessionEvent] = []
        while let event = seam.next(for: id) {
            audits[id]?.check(event)
            events.append(event)
        }
        return events
    }

    /// The rules a reader's stream broke so far.
    func violations(_ id: UInt64) -> [SessionStreamAudit.Rule] {
        audits[id]?.violations.map(\.rule) ?? []
    }

    /// The session of this root as the engine keeps it.
    func session(_ process: ProcessKey, _ agent: AgentKey = EngineRegistry.agent) -> AgentSession? {
        seam.engine.session(process, agent)
    }

    /// The kind of each event and the pid of its session's root, for comparing streams in tests.
    static func shape(_ events: [SessionEvent]) -> [String] {
        events.map { event in
            switch event {
            case let .opened(session, _): "opened \(session.root.process.pid)\(session.life.isEnded ? " over" : "")"
            case let .changed(session, _): "changed \(session.root.process.pid)"
            case let .ended(session, _): "ended \(session.root.process.pid)"
            case let .gap(gap): "gap \(gap.reason)"
            case .resynchronized: "marker"
            case .notObserving: "not observing"
            }
        }
    }
}
