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
        /// A process of it, which says what is known of the program it was recognized by, and when.
        var member: MadeProcess?

        func program(at now: Double) -> SessionRootProgram {
            member?.rootProgram(at: now) ?? MadeSession.agentProgram
        }

        /// The user its root runs as, which goes by its number: the person, root, another who has a login, or one who
        /// is known for that only some seconds later.
        func owner(at now: Double) -> Observed<UInt32> {
            switch root.process.pid % 6 {
            case 0: .known(0)
            case 2 where now < opens + 10: .unknown(.notReported)
            case 1, 2: .known(MadeSession.another)
            default: .known(MadeSession.person)
            }
        }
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
    /// How many the feed told of and then said to be another login's.
    private(set) var takenBack = 0

    /// Makes sessions that no process of the world is in, and tells of some that one is in. Of a session whose program
    /// no answer knows, or not for long, the feed says nothing either.
    init(of processes: [WorldProcess], _ random: inout SeededGenerator) {
        let told = processes.filter { $0.made.session?.process.pid ?? 0 > 1000 && $0.made.rootForgottenAt == nil }
        let roots = (301 ... Int32(306)).map { (MadeSession.root($0), MadeProcess?.none) }
            + told.compactMap { process in process.made.session.map { ($0, process.made) } }
        lives = roots.map { root, member in
            let opens = random.seconds(0 ... FlowWorld.length)
            let closes = opens + (random.oneIn(3) ? 1000 : random.seconds(1 ... 60))
            return Life(root: root, opens: opens, closes: closes, member: member)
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
            note(made, .goingOn)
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
                    note(ended, Self.end(of: ended).map { .ended($0) })
                }
            } else if made == nil {
                let made = MadeSession(
                    root: life.root, rootProgram: life.program(at: now), firstSeen: now, owner: life.owner(at: now)
                )
                running[life.root] = made
                events.append(.opened(made.session, at: CoreBench.streamTime(now)))
                if isTold {
                    note(made, .goingOn)
                }
            } else if var made, made.rootProgram != life.program(at: now) || made.owner != life.owner(at: now) {
                made.rootProgram = life.program(at: now)
                made.owner = life.owner(at: now)
                running[life.root] = made
                events.append(.changed(made.session, at: CoreBench.streamTime(now)))
                if isTold {
                    note(made, .goingOn)
                }
            }
        }
        latest = now
        return events
    }

    /// Notes what the store should say of a session once the feed told of it: nothing, where it is another login's.
    private mutating func note(_ made: MadeSession, _ said: Told?) {
        let isAnothers = made.owner == .known(MadeSession.another)
        takenBack += isAnothers && told[made.root] != nil ? 1 : 0
        told[made.root] = isAnothers ? nil : said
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
        for made in running.values where told[made.root] == .goingOn {
            let program = FlowRootProgram(made.rootProgram, of: made.root)
            #expect(stored[made.root]?.rootProgram == program, "seed \(seed)")
        }
    }
}
