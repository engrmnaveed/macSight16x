// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightSampling
import Testing

/// What a person sees when Sight starts beside an agent that runs the same agent below itself: one session, whatever
/// order the signatures are read in (M2-29, N4). The whole way: the sampler's core and its signing book on a made-up
/// Mac, and the session engine on what they tell. The engine's own half of the promise is
/// `SessionReadFromTheTopTests`, the sampler's `SigningFromTheTopTests`.
struct SessionsOfTheFirstPassTests {
    typealias Engine = SessionEngine<OneAgent>

    /// Knows one agent, by who signed its program.
    struct OneAgent: SessionAgentRecognizer {
        let identity: RegistryIdentity

        init() throws {
            identity = try RegistryIdentity(sequence: 1, digest: #require(RegistryDigest(bytes: [UInt8](1 ... 32))))
        }

        var fullIdentity: RecognizerIdentity {
            RecognizerIdentity(registry: identity)
        }

        func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
            guard process.signing == .known(Fixture.signing("agent")) else { return nil }
            return AgentMatch(agent: AgentKey(rawValue: "example-agent"), rule: .codeSignature)
        }

        func facts(of _: AgentKey) -> SessionAgentFacts? {
            SessionAgentFacts(kind: .agent, surface: .cli, defaultScope: nil)
        }
    }

    /// The engine on what the sampler tells, and one given each program's signature with the program.
    struct Engines {
        var mac: FamilyMac
        var late: Engine
        var once: Engine

        init(_ mac: FamilyMac) throws {
            self.mac = mac
            let home = try #require(ProjectRule(home: "/Users/example"))
            late = try Engine(recognizer: OneAgent(), began: Fixture.at(-1), home: home, startsAreExact: false)
            once = late
        }

        /// The next look, what it tells read by both, and the focus on the session's root from then on.
        mutating func look() {
            for event in mac.look() {
                late.apply(event)
                once.apply(Self.known(event))
            }
            late.settle()
            once.settle()
            let focus = Set(late.sessions.keys.map(\.process))
            if let now = mac.driver.core.state.lastCompletedLook {
                mac.driver.core.setProcessAttention(
                    Attention(isWatched: true, focus: focus),
                    at: .milliseconds(Int64((now.timeIntervalSince(Fixture.start) * 1000).rounded()) + 20)
                )
            }
        }

        /// The event as one that knew who signed each program from the start would have given it.
        static func known(_ event: ProcessEvent) -> ProcessEvent {
            func signed(_ process: ObservedProcess) -> ObservedProcess {
                var process = process
                if case let .known(path) = process.executablePath {
                    process.signing = .known(FamilyMac.signature(of: path))
                }
                return process
            }
            return switch event {
            case let .appeared(process): .appeared(signed(process))
            case let .changed(process): .changed(signed(process))
            case let .exited(process): .exited(signed(process))
            case .gap, .resynchronized, .firstPassEnded: event
            }
        }

        /// All that an engine says of the family, but for when it found it out and the random identifier of a project.
        static func says(_ engine: Engine, of keys: [ProcessKey]) -> [String] {
            let sessions = engine.sessions.values.map { session in
                """
                \(session.root) \(String(describing: session.agent)) \(session.registry) \(session.rootProgram) \
                \(session.chain) \(String(describing: session.replaced)) \(String(describing: session.rootNowIn)) \
                \(session.owner) \(session.strength) \(session.host) \(session.project) \(session.projectID != nil) \
                \(session.life) \(String(describing: session.end)) \(session.counts) \(session.gaps) \
                \(session.boundsAreKnown)
                """
            }
            let answers = keys.map { key in "\(key.pid) \(String(describing: engine.answer(for: key)))" }
            return sessions.sorted() + answers
        }
    }

    /// What went wrong with one Mac: more than one session at some look, or not what the other engine says at the end.
    static func problem(_ mac: FamilyMac) throws -> String? {
        var engines = try Engines(mac)
        let keys = mac.family.keys
        let agent = try #require(mac.family.members.firstIndex { $0.program == "agent" })
        while !engines.late.isFirstPassOver, engines.mac.looks < 40 {
            engines.look()
            let roots = engines.late.sessions.keys.map(\.process)
            guard roots.isEmpty || roots == [keys[agent]] else {
                return "sessions of \(roots.map(\.pid).sorted()) at look \(engines.mac.looks)"
            }
        }
        guard engines.late.isFirstPassOver else { return "the first pass is not over" }
        guard engines.late.sessions.count == 1 else { return "no session" }
        guard keys.allSatisfy({ engines.late.answer(for: $0)?.awaitsSignature == false }) else {
            return "an answer is not final"
        }
        let (late, once) = (Engines.says(engines.late, of: keys), Engines.says(engines.once, of: keys))
        return zip(late, once).first { $0 != $1 }.map { "not as known from the start:\n  \($0)\n  \($1)" }
    }

    @Test(arguments: [Family.line, .branches], SigningFromTheTopTests.holders)
    func `an agent that runs itself below is one session, in whatever order they are listed`(
        family: Family,
        holders: Set<Int>
    ) throws {
        var problems: [String] = []
        for order in Family.orders(of: family.members.count) {
            if let problem = try Self.problem(FamilyMac(family, listed: order, holders: holders)) {
                problems.append("\(order): \(problem)")
            }
        }
        #expect(problems.isEmpty, "\(problems.count) of 720 orders, the first: \(problems.first ?? "")")
    }

    /// The core's own budget for the first pass (`nil`), which reads them all at once, and the ordinary one.
    @Test(arguments: [Family.line, .branches], [nil, SigningBudget.proposed(for: .seconds(1))])
    func `so it is within the budgets the sampler gives`(family: Family, budget: SigningBudget?) throws {
        for holders in SigningFromTheTopTests.holders {
            for order in [[0, 1, 2, 3, 4, 5], [5, 4, 3, 2, 1, 0], [4, 5, 2, 3, 0, 1]] {
                let mac = FamilyMac(family, listed: order, holders: holders, budget: budget)
                #expect(try Self.problem(mac) == nil, "\(order), holders \(holders.sorted())")
            }
        }
    }

    /// The stated limit (actors-and-agents §4): the check of the agent above fails, the one below is read meanwhile,
    /// and the later check of the one above does read it. Two sessions, where one is meant.
    @Test func `one above that is read only at a later try leaves the one below a session of its own`() throws {
        var mac = FamilyMac(.line)
        let keys = mac.family.keys
        mac.failing[keys[2]] = 1
        var engines = try Engines(mac)
        while engines.mac.looks < 40 {
            engines.look()
        }
        #expect(engines.late.isFirstPassOver)
        #expect(Set(engines.late.sessions.keys.map(\.process)) == [keys[2], keys[4]])
        #expect(engines.once.sessions.keys.map(\.process) == [keys[2]])
        // It says that it may have missed one it was started inside.
        #expect(engines.late.sessions.values.first { $0.root.process == keys[4] }?.chain.isComplete == false)
    }
}
