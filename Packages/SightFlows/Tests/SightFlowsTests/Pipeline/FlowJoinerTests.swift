// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// From the session seam's answer to who a connection is stored under, and when an answer is final.
struct FlowJoinerTests {
    private static let joiner = FlowJoiner(personUserID: 501, agents: FlowAgents([
        (Fixture.agentKey, FlowAgent(kind: .bot, name: ObservedString("Example Bot"))),
        (Fixture.agentKey, FlowAgent(kind: .agent, name: nil)),
    ]), browsers: MadeProcess.signedBrowsers)

    private static func attribution(
        _ process: MadeProcess,
        at elapsed: Double = 0,
        _ circumstances: FlowJoiner.Circumstances = .init()
    ) throws -> FlowAttribution {
        try joiner.attribution(of: .known(process.key), process.answer(at: elapsed), circumstances)
    }

    // MARK: - Joining

    @Test func `an app, a program and an agent's tool each name themselves`() throws {
        let app = try Self.attribution(.app(10))
        #expect(app.actor.key == ActorKey(of: .app(bundlePath: ObservedString("/Applications/Example.app"))))
        #expect(app.tool == .subjectItself)
        #expect(app.session == nil)
        #expect(app.rootRunning == nil)

        let tool = try Self.attribution(.tool(11))
        #expect(tool.actor.key == ActorKey(of: .session(Fixture.root)))
        #expect(tool.actor.kind == .bot)
        #expect(tool.actor.fallbackName?.text == ObservedString("Example Bot"))
        #expect(tool.tool == .namedByProcess)
        #expect(tool.rootRunning == .unknown(.notReported), "neither the feed nor a record says")

        var root = MadeProcess(pid: 12)
        root.session = SessionRoot(process: root.key, agent: Fixture.agentKey, rule: .codeSignature)
        let itself = try Self.attribution(root)
        #expect(itself.tool == .subjectItself)
        #expect(itself.rootRunning == .known(true), "its own record has no exit")
    }

    /// A process that the session seam says is the example browser, and whether it is by the list.
    struct Named: CustomTestStringConvertible {
        let testDescription: String
        let process: MadeProcess
        var list = MadeProcess.signedBrowsers
        /// Whether the program is an actor of its own, by its path.
        let isItself: Bool
        /// Whether where it connects may be stored, where that is another thing.
        var isKept: Bool?
    }

    static let named = [
        Named(testDescription: "the browser itself", process: .browser(10), isItself: false),
        Named(testDescription: "a program somebody put into it", process: .planted(10), isItself: true),
        // What may not be told stays the browser's: nobody can say that it is anybody else's.
        Named(
            testDescription: "one there whose signature is still to come",
            process: .planted(10, signedAt: nil), isItself: false
        ),
        Named(testDescription: "a program it started elsewhere", process: .started(10), isItself: true),
        Named(
            testDescription: "one it started elsewhere whose signature is still to come",
            process: .started(10, signedAt: nil), isItself: true
        ),
        Named(testDescription: "one it started that its own team signed", process: with(.started(10)) {
            $0.signing = MadeProcess.browser(10).signing
        }, isItself: false),
        // As what connects for the web pages that the browser shows.
        Named(testDescription: "one it started that is on the list", process: with(.helper(10)) {
            $0.bundle = MadeProcess.browser(10).bundle
        }, isItself: false),
        Named(
            testDescription: "a program put into a browser that nobody is known to sign",
            process: .planted(10), list: MadeProcess.browsers, isItself: false
        ),
        Named(testDescription: "an app that is on no list", process: .app(10), isItself: false, isKept: true),
        Named(testDescription: "one put into it that may have lost its session", process: with(.planted(10)) {
            $0.mayHaveLostSession = true
        }, isItself: true, isKept: false),
        Named(testDescription: "one put into it, in an agent's session", process: with(.planted(10)) {
            $0.session = Fixture.root
        }, isItself: false, isKept: true),
    ]

    private static func with(_ process: MadeProcess, _ change: (inout MadeProcess) -> Void) -> MadeProcess {
        var process = process
        change(&process)
        return process
    }

    /// Were it left under the browser's name, a page would show none of its places, or blame the browser for them.
    @Test(arguments: named) func `a program that is not the browser's is an actor of its own`(test: Named) throws {
        var joiner = Self.joiner
        joiner.browsers = test.list
        let answer = test.process.answer(at: 0)
        let attribution = try joiner.attribution(of: .known(test.process.key), answer, .init())
        let itself = AttributedActor.program(path: ObservedString(test.process.path))
        #expect(attribution.actor.key == ActorKey(of: test.isItself ? itself : test.process.actor))
        #expect(attribution.process?.path.value == ObservedString(test.process.path))
        #expect(attribution.strength == .observed)
        // Whoever reads it back by the same list says the same of it.
        let isKept = BrowserRule.decision(for: BrowserEvidence(attribution), in: test.list).isKept
        #expect(isKept == test.isKept ?? test.isItself)
        #expect(!test.isItself || !test.list.isKnownBrowser(attribution))
    }

    @Test func `an agent the registry does not name is still an agent, with no name`() throws {
        var joiner = Self.joiner
        joiner.agents = .none
        let process = MadeProcess.tool(11)
        let attribution = try joiner.attribution(of: .known(process.key), process.answer(at: 0), .init())
        #expect(attribution.actor.kind == .agent)
        #expect(attribution.actor.fallbackName == nil)
    }

    /// With no answer the process's key is all there is. With no process there is not even that, and nothing more will
    /// be learned: the answer is not provisional.
    @Test func `what is not known is not made up`() throws {
        let process = MadeProcess(pid: 10, knownAt: nil)
        let unanswered = try Self.attribution(process)
        #expect(unanswered.actor.key.kind == .notKnown)
        #expect(unanswered.strength == .none)
        #expect(unanswered.process?.key == process.key)
        #expect(unanswered.process?.path == .unknown(.notReported))
        #expect(unanswered.process?.account == .unknown(.notReported))
        #expect(unanswered.joinFlags == .provisional)

        let nobody = try Self.joiner.attribution(of: .unknown(.notCovered), .notYet, .init())
        #expect(nobody.process == nil)
        #expect(nobody.tool == .notKnown(.notCovered))
        #expect(nobody.joinFlags == [])
    }

    /// The one place of the pipeline that says whose account a stored process belongs to. `FlowAccountTests` has the
    /// rule by every kind of number.
    @Test func `a process is the person's own by its user ID`() throws {
        var record = MadeProcess(pid: 10).record(at: 0)
        #expect(try Self.joiner.stored(record).account == .known(.person))
        record.ownerUserID = .known(502)
        #expect(try Self.joiner.stored(record).account == .known(.another))
        record.ownerUserID = .known(0)
        #expect(try Self.joiner.stored(record).account == .unknown(.notCovered))
        record.ownerUserID = .unknown(.notReported)
        #expect(try Self.joiner.stored(record).account == .unknown(.notReported))
        record.ownerUserID = .unknown(.notCovered)
        #expect(try Self.joiner.stored(record).account == .unknown(.notCovered))
    }

    // MARK: - Answers

    @Test func `news of a process between two readings makes no answer`() throws {
        let process = MadeProcess(pid: 10)
        let record = process.record(at: 0)
        func answered(_ actor: AttributedActor, mayHaveLost: Bool = false) -> SessionAttribution {
            .answered(ProcessAnswer(attribution: Attribution(
                process: process.key, actor: actor, enclosing: nil, link: .itself, walkEnd: .launchd,
                responsibility: .itself
            ), mayHaveLostSession: mayHaveLost, rootProgram: nil))
        }
        let one = answered(process.actor)
        #expect(FlowAnswer(one, [record], one, of: process.key).answer != nil)
        #expect(FlowAnswer(one, [record], answered(.system), of: process.key) == .notYet)
        #expect(FlowAnswer(one, [record], .notYetResolved, of: process.key) == .notYet)
        #expect(FlowAnswer(.notYetSeen, [], .notYetSeen, of: process.key) == .notYet)
        #expect(FlowAnswer(one, [], one, of: process.key) == .notYet, "its own record is gone")
        #expect(FlowAnswer(one, [MadeProcess(pid: 11).record(at: 0)], one, of: process.key) == .notYet)
        #expect(FlowAnswer(one, [record], one, of: MadeProcess(pid: 11).key) == .notYet)

        let maybe = answered(process.actor, mayHaveLost: true)
        let lost = FlowAnswer(maybe, [record], maybe, of: process.key)
        #expect(try Self.joiner.attribution(of: .known(process.key), lost, .init()).joinFlags == .mayHaveLostSession)
    }

    /// One process of a walk: whether its signature is there, and whether it has exited.
    enum Record: Sendable {
        case signed, unsigned, unreadable, exited
    }

    /// The records from a process up, whether its actor is the session of the second one, and whether that is final.
    struct Walk: Sendable {
        let records: [Record]
        var isInSession = false
        let isFinal: Bool
    }

    static let walks: [Walk] = [
        Walk(records: [.signed], isFinal: true),
        Walk(records: [.unsigned], isFinal: false),
        Walk(records: [.unreadable], isFinal: true),
        Walk(records: [.exited], isFinal: true),
        Walk(records: [.signed, .unsigned], isFinal: false),
        Walk(records: [.unsigned, .signed], isFinal: false),
        Walk(records: [.signed, .signed, .unsigned], isFinal: false),
        Walk(records: [.signed, .signed, .unsigned], isInSession: true, isFinal: true),
        Walk(records: [.signed, .unsigned], isInSession: true, isFinal: false),
        Walk(records: [.unsigned, .signed], isInSession: true, isFinal: false),
        Walk(records: [.exited, .signed], isInSession: true, isFinal: true),
    ]

    @Test(arguments: walks) func `an answer is final once no signature it rests on is still to come`(walk: Walk) {
        let records = walk.records.enumerated().map { index, kind in
            var process = MadeProcess(pid: Int32(10 + index))
            process.signedAt = kind == .signed ? 0 : nil
            process.exitAt = kind == .exited ? 0 : nil
            var record = process.record(at: 0)
            if kind == .unreadable {
                record.signing = .unknown(.notCovered)
            }
            return record
        }
        var process = MadeProcess(pid: 10)
        if walk.isInSession {
            process.session = MadeSession.root(11)
        }
        let answered = SessionAttribution.answered(ProcessAnswer(attribution: Attribution(
            process: process.key, actor: process.actor, enclosing: walk.isInSession ? SessionChain.none : nil,
            link: .itself, walkEnd: .launchd, responsibility: .itself
        ), mayHaveLostSession: false, rootProgram: walk.isInSession ? .notKnown : nil))
        #expect(FlowAnswer(answered, records, answered, of: process.key).isFinal == walk.isFinal)
        #expect(!FlowAnswer.notYet.isFinal)
    }

    /// A program a session was recognized by, and what the records say of the root: nothing, or a record of it.
    struct RootWait: Sendable {
        let program: SessionRootProgram
        var root: MadeProcess?
        let isFinal: Bool

        /// The root, still running the program it was recognized by.
        static let running = MadeProcess(pid: 9, path: "/opt/example/bin/example-agent", signedAt: nil)

        static func root(_ change: (inout MadeProcess) -> Void) -> MadeProcess {
            var root = running
            change(&root)
            return root
        }
    }

    static let rootWaits: [RootWait] = [
        RootWait(program: RootKind.agent.unsigned, isFinal: false),
        RootWait(program: RootKind.agent.unsigned, root: RootWait.running, isFinal: false),
        // Its record has the signature, and the session's program will have it next.
        RootWait(program: RootKind.agent.unsigned, root: RootWait.root { $0.signedAt = 0 }, isFinal: false),
        RootWait(program: RootKind.agent.unsigned, root: RootWait.root { $0.exitAt = 0 }, isFinal: true),
        RootWait(
            program: RootKind.agent.unsigned,
            root: RootWait.root { ($0.path, $0.signedAt) = ("/opt/example/bin/another", 0) },
            isFinal: true
        ),
        RootWait(program: RootKind.agent.program, isFinal: true),
        RootWait(
            program: SessionRootProgram(path: RootKind.agent.program.path, signing: .unknown(.notCovered)),
            isFinal: true
        ),
        RootWait(program: .notKnown, isFinal: true),
    ]

    /// The root need not be among the records, as when a process between has exited.
    @Test(arguments: rootWaits) func `an answer waits for the signature its session's program lacks`(test: RootWait) {
        let process = RootKind.agent.process(10)
        let answered = SessionAttribution.answered(ProcessAnswer(attribution: Attribution(
            process: process.key, actor: process.actor, enclosing: SessionChain.none, link: .ancestor(depth: 1),
            walkEnd: .launchd, responsibility: .itself
        ), mayHaveLostSession: false, rootProgram: test.program))
        let records = [process.record(at: 0)] + (test.root.map { [$0.record(at: 0)] } ?? [])
        #expect(FlowAnswer(answered, records, answered, of: process.key).isFinal == test.isFinal)
    }

    // MARK: - Asking

    @Test func `each process is asked about once, the longest due first`() {
        var asks = FlowAsks()
        let keys = (1 ... 3).map { MadeProcess(pid: $0).key }
        asks.ask(keys[0], at: .seconds(3))
        asks.ask(keys[1], at: .seconds(1))
        asks.ask(keys[0], at: .seconds(2))
        asks.ask(keys[0], at: .seconds(9))
        asks.ask(keys[2], at: .seconds(5))
        #expect(asks.nextDue == .seconds(1))
        #expect(asks.take(at: .milliseconds(999)) == nil)
        #expect(asks.take(at: .seconds(4)) == keys[1])
        #expect(asks.nextDue == nil, "one at a time")
        #expect(asks.take(at: .seconds(4)) == nil)
        asks.finish()
        #expect(asks.take(at: .seconds(4)) == keys[0])
        asks.finish()
        #expect(asks.nextDue == .seconds(5))
        asks.clear()
        #expect(asks.nextDue == nil)
    }
}
