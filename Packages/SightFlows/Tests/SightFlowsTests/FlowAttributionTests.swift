// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// Who a connection is attributed to, as the store keeps it, and what the parts of that answer may say together.
@Suite("Attributions")
struct FlowAttributionTests {
    /// An attribution with one part replaced.
    func attribution(
        process: FlowProcess? = Fixture.process(),
        actor: FlowActor = FlowActor(of: .session(Fixture.root), sessionKind: .agent),
        session: SessionRoot? = Fixture.root,
        strength: AttributionStrength = .observed,
        chainComplete: Bool? = true,
        rootRunning: FlowFact<Bool>? = .known(true),
        joinFlags: JoinFlags = [],
        tool: FlowTool = .subjectItself
    ) throws(FlowValueRefusal) -> FlowAttribution {
        try FlowAttribution(
            process: process,
            actor: actor,
            session: session,
            strength: strength,
            chainComplete: chainComplete,
            rootRunning: rootRunning,
            joinFlags: joinFlags,
            tool: tool
        )
    }

    let program = FlowActor(of: .program(path: Fixture.programPath), sessionKind: nil)

    @Test func `a session carries its chain and its root's state, and nothing else does`() throws {
        _ = try attribution()
        _ = try attribution(actor: program, session: nil, chainComplete: nil, rootRunning: nil)
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try attribution(chainComplete: nil)
        })
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try attribution(rootRunning: nil)
        })
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try attribution(actor: program, session: nil, chainComplete: true, rootRunning: nil)
        })
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try attribution(actor: program, session: nil, chainComplete: nil, rootRunning: .known(false))
        })
    }

    @Test func `an agent has a session, and the session is the actor's agent`() {
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try attribution(session: nil, chainComplete: nil, rootRunning: nil)
        })
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try attribution(actor: program)
        })
        let other = SessionRoot(
            process: Fixture.rootKey,
            agent: AgentKey(rawValue: "other-agent"),
            rule: .codeSignature
        )
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try attribution(session: other)
        })
    }

    @Test func `strength none exactly when nothing is known, remembered only for a session`() throws {
        let nobody = FlowActor(of: .notKnown(.notReported), sessionKind: nil)
        _ = try attribution(actor: nobody, session: nil, strength: .none, chainComplete: nil, rootRunning: nil)
        #expect(Fixture.refuses(.strengthDoesNotFitActor) { () throws(FlowValueRefusal) in
            try attribution(actor: nobody, session: nil, strength: .observed, chainComplete: nil, rootRunning: nil)
        })
        #expect(Fixture.refuses(.strengthDoesNotFitActor) { () throws(FlowValueRefusal) in
            try attribution(strength: .none)
        })
        _ = try attribution(strength: .remembered)
        #expect(Fixture.refuses(.strengthDoesNotFitActor) { () throws(FlowValueRefusal) in
            try attribution(actor: program, session: nil, strength: .remembered, chainComplete: nil, rootRunning: nil)
        })
    }

    @Test func `join flags never contradict each other or the answer`() throws {
        _ = try attribution(joinFlags: [.provisional, .afterWait, .insideProcessGap])
        _ = try attribution(joinFlags: [.revised])
        _ = try attribution(actor: program, session: nil, chainComplete: nil, rootRunning: nil, joinFlags: [
            .mayHaveLostSession,
        ])
        #expect(Fixture.refuses(.joinFlagsDisagree) { () throws(FlowValueRefusal) in
            try attribution(joinFlags: [.provisional, .revised])
        })
        #expect(Fixture.refuses(.joinFlagsDisagree) { () throws(FlowValueRefusal) in
            try attribution(joinFlags: [.mayHaveLostSession])
        })
    }

    @Test func `a tool is named by the process only when its name is known`() throws {
        _ = try attribution(tool: .namedByProcess)
        #expect(Fixture.refuses(.toolWithoutName) { () throws(FlowValueRefusal) in
            try attribution(process: Fixture.process(name: .unknown(.notReported)), tool: .namedByProcess)
        })
        #expect(Fixture.refuses(.toolWithoutName) { () throws(FlowValueRefusal) in
            try attribution(process: nil, tool: .namedByProcess)
        })
        _ = try attribution(process: nil, tool: .notKnown(.notReported))
    }

    @Test func `the attribution of a resolver's answer`() throws {
        let answer = Attribution(
            process: Fixture.processKey,
            actor: .session(Fixture.root),
            enclosing: SessionChain(sessions: [], leftOut: 0, isComplete: false),
            link: .ancestor(depth: 2),
            walkEnd: .launchd,
            responsibility: .itself
        )
        let made = try FlowAttribution(
            answer,
            sessionKind: .bot,
            process: Fixture.process(),
            rootRunning: .known(true),
            joinFlags: [.afterWait],
            tool: .namedByProcess
        )
        #expect(made.session == Fixture.root)
        #expect(made.actor.kind == .bot)
        #expect(made.strength == .observed)
        #expect(made.chainComplete == false)
        #expect(made.joinFlags == [.afterWait])
        #expect(Fixture.refuses(.processDisagrees) { () throws(FlowValueRefusal) in
            try FlowAttribution(
                answer,
                sessionKind: .bot,
                process: Fixture.process(ProcessKey(pid: 1, startMicroseconds: 1)),
                rootRunning: .known(true),
                joinFlags: [],
                tool: .subjectItself
            )
        })
    }

    @Test func `the attribution of an answer with no session`() throws {
        let answer = Attribution(
            process: Fixture.processKey,
            actor: .app(bundlePath: Fixture.appPath),
            enclosing: nil,
            link: .itself,
            walkEnd: .parentGone,
            responsibility: .itself
        )
        let made = try FlowAttribution(
            answer,
            sessionKind: nil,
            process: nil,
            rootRunning: nil,
            joinFlags: [.mayHaveLostSession],
            tool: .subjectItself
        )
        #expect(made.session == nil)
        #expect(made.chainComplete == nil)
        #expect(made.strength == .incomplete)
        #expect(made.actor.kind == .app)
    }

    @Test func `the process's facts keep the account, never the account's number`() {
        let record = ObservedProcess(
            key: Fixture.processKey,
            source: .sampling,
            parent: .known(Fixture.rootKey),
            ownerUserID: .known(501),
            executablePath: .known(Fixture.programPath),
            name: .known(ObservedString("example-tool")),
            signing: .unknown(.notReported),
            workingDirectory: .known(ObservedString("/Users/example/project")),
            responsible: .unknown(.notCovered),
            firstSeen: Fixture.time(0),
            lastSeen: Fixture.time(5),
            exit: nil
        )
        #expect(FlowProcess(record, personUserID: 501).account == .known(.person))
        #expect(FlowProcess(record, personUserID: 502).account == .known(.another))
        var unknownOwner = record
        unknownOwner.ownerUserID = .unknown(.notReported)
        #expect(FlowProcess(unknownOwner, personUserID: 501).account == .unknown(.notReported))
        let made = FlowProcess(record, personUserID: 501)
        #expect(made.key == Fixture.processKey)
        #expect(made.path == .known(Fixture.programPath))
        #expect(made.parent == .known(Fixture.rootKey))
    }

    @Test func `join flags and tools read back from their codes, and an unknown bit or code is refused`() throws {
        for flags in [JoinFlags.provisional, .insideProcessGap, .afterWait, .mayHaveLostSession, .revised, .all] {
            #expect(try JoinFlags(code: flags.code) == flags)
        }
        #expect(JoinFlags.all.code == 0b11111)
        #expect(Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in try JoinFlags(code: 0b100000) })
        #expect(Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in try JoinFlags(code: -1) })
        for tool in [FlowTool.subjectItself, .namedByProcess, .notKnown(.notReported), .notKnown(.notCovered)] {
            #expect(try FlowTool(code: tool.code, unknownCode: tool.unknownCode?.code) == tool)
        }
        #expect(Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in
            try FlowTool(code: 3, unknownCode: nil)
        })
        #expect(Fixture.refuses(.valueAndReasonDisagree) { () throws(FlowValueRefusal) in
            try FlowTool(code: 0, unknownCode: 2)
        })
        #expect(Fixture.refuses(.valueAndReasonDisagree) { () throws(FlowValueRefusal) in
            try FlowTool(code: 2, unknownCode: nil)
        })
    }
}
