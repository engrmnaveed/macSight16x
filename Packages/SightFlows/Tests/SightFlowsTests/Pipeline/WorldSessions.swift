// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// The session feed of a made-up world: sessions that come and go, told as the seam's contract has it, with a resync
/// now and then. Its streams are held to the contract's own audit.
struct WorldSessions {
    /// A session as it truly is, with its times in seconds of the pipeline's clock.
    struct Life {
        let root: SessionRoot
        let opens: Double
        let closes: Double
    }

    /// What the store should say of a session.
    enum Told: Hashable {
        case goingOn
        case ended(FlowSessionEnd)
        /// An opening or a resync left it out.
        case missing
    }

    private let lives: [Life]
    private var audit = SessionStreamAudit()
    /// The sessions it knows to go on, by the time of their first sighting.
    private var running: [SessionRoot: MadeSession] = [:]
    private var over: Set<SessionRoot> = []
    private var latest: Double
    /// The last moment the stream gave.
    private var lastMoment: Double?
    private(set) var told: [SessionRoot: Told] = [:]
    private(set) var violations = 0

    init(_ random: inout SeededGenerator) {
        lives = (301 ... Int32(306)).map { pid in
            let opens = random.seconds(0 ... FlowWorld.length)
            let closes = opens + (random.oneIn(3) ? 1000 : random.seconds(1 ... 60))
            return Life(root: MadeSession.root(pid), opens: opens, closes: closes)
        }
        latest = 0
    }

    /// Sight stopped, having stored this much. The feed after it is a new one and knows nothing.
    mutating func stop(_ stored: [SessionRoot: FlowSession]) {
        endStream()
        running = [:]
        told = stored.mapValues { $0.end.map { .ended($0) } ?? .missing }
    }

    /// The person erased everything.
    mutating func erase() {
        endStream()
        told = [:]
    }

    private mutating func endStream() {
        violations += audit.violations.count
        audit = SessionStreamAudit()
        lastMoment = nil
    }

    /// The opening of a new subscription.
    mutating func opening(at now: Double) -> [SessionEvent] {
        _ = look(at: now, isTold: false)
        return checked(restated(at: now))
    }

    /// What happened since the last look, or a resync that says it whole.
    mutating func events(at now: Double, _ random: inout SeededGenerator) -> [SessionEvent] {
        let from = lastMoment ?? latest
        guard random.oneIn(12), let gap = ObservationGap(
            from: CoreBench.streamTime(from), to: CoreBench.streamTime(now), reason: .subscriberFellBehind
        ) else {
            return checked(look(at: now, isTold: true))
        }
        _ = look(at: now, isTold: false)
        return checked([.gap(gap)] + restated(at: now))
    }

    private mutating func restated(at now: Double) -> [SessionEvent] {
        told = told.mapValues { $0 == .goingOn ? .missing : $0 }
        let events = running.values.sorted { $0.root.process.pid < $1.root.process.pid }.map { made in
            told[made.root] = .goingOn
            return SessionEvent.opened(made.session, at: CoreBench.streamTime(now))
        }
        return events + [.resynchronized]
    }

    /// Sees what goes on now. What it says of it is given, and noted as told when it will be.
    private mutating func look(at now: Double, isTold: Bool) -> [SessionEvent] {
        var events: [SessionEvent] = []
        for life in lives where life.opens <= now && !over.contains(life.root) {
            let made = running[life.root]
            if life.closes <= now {
                running[life.root] = nil
                over.insert(life.root)
                guard let ended = made?.ended(lastSeen: max(latest, made?.firstSeen ?? now), foundGone: now) else {
                    continue
                }
                events.append(.ended(ended.session, at: CoreBench.streamTime(now)))
                if isTold {
                    told[life.root] = Self.end(of: ended).map { .ended($0) }
                }
            } else if made == nil {
                let made = MadeSession(root: life.root, firstSeen: now)
                running[life.root] = made
                events.append(.opened(made.session, at: CoreBench.streamTime(now)))
                if isTold {
                    told[life.root] = .goingOn
                }
            }
        }
        latest = now
        return events
    }

    private static func end(of made: MadeSession) -> FlowSessionEnd? {
        made.end.flatMap {
            try? FlowSessionEnd(
                lastSeen: Fixture.time($0.lastSeen), foundGone: Fixture.time($0.foundGone), isExact: false
            )
        }
    }

    private mutating func checked(_ events: [SessionEvent]) -> [SessionEvent] {
        for event in events {
            audit.check(event)
            if event != .resynchronized {
                lastMoment = latest
            }
        }
        return events
    }

    /// Holds what the store has to what was told.
    func check(_ stored: [SessionRoot: FlowSession], seed: UInt64) {
        #expect(violations + audit.violations.count == 0, "seed \(seed): the world's sessions")
        #expect(Set(stored.keys) == Set(told.keys), "seed \(seed)")
        for (root, told) in told {
            switch told {
            case .goingOn: #expect(stored[root]?.end == nil, "seed \(seed)")
            case let .ended(end): #expect(stored[root]?.end == end, "seed \(seed)")
            case .missing: #expect(stored[root]?.end?.isExact == false, "seed \(seed)")
            }
        }
    }
}
