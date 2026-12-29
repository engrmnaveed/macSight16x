// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// The program a session was recognized by, as a flow and a session carry it.
struct FlowRootProgramTests {
    static let path = ObservedString("/opt/example/bin/example-agent")
    static let signing = MadeProcess.signature("com.example.agent", team: "EXAMPLETEAM")

    static func record(_ path: Observed<ObservedString>, _ signing: Observed<SigningIdentity>) -> ObservedProcess {
        ObservedProcess(
            key: Fixture.rootKey,
            source: .sampling,
            parent: .unknown(.notReported),
            ownerUserID: .known(501),
            executablePath: path,
            name: .unknown(.notReported),
            signing: signing,
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notReported),
            firstSeen: CoreBench.streamTime(0),
            lastSeen: CoreBench.streamTime(0),
            exit: nil
        )
    }

    /// A missing fact keeps the reason its record gave, since a signature that is still to come and one that cannot be
    /// read are told apart by it.
    @Test func `it says what the engine says, a missing fact with its reason`() {
        let whole = SessionRootProgram(of: Self.record(.known(Self.path), .known(Self.signing)))
        let given = FlowRootProgram(whole, of: Fixture.root)
        #expect(given == FlowRootProgram(session: Fixture.root, path: .known(Self.path), signing: .known(Self.signing)))
        #expect(given.isKnown)

        for reason in UnknownReason.allCases {
            let unsigned = SessionRootProgram(of: Self.record(.known(Self.path), .unknown(reason)))
            #expect(FlowRootProgram(unsigned, of: Fixture.root).signing.unknownCode == UnknownCode(reason))
            #expect(FlowRootProgram(unsigned, of: Fixture.root).isKnown)
        }
        let bySignature = SessionRootProgram(of: Self.record(.unknown(.notCovered), .known(Self.signing)))
        #expect(FlowRootProgram(bySignature, of: Fixture.root).path.unknownCode == .notCovered)
        #expect(FlowRootProgram(bySignature, of: Fixture.root).isKnown)

        let nothing = FlowRootProgram(.notKnown, of: Fixture.root)
        #expect(nothing == .notKnown(Fixture.root))
        #expect(!nothing.isKnown)
        #expect(nothing.session == Fixture.root)
    }

    /// A session is always named by a rule, so of one whose stored row does not say which, this says that nobody knows.
    @Test func `the rule that recognized it is known unless its row does not say`() {
        #expect(FlowRootProgram.notKnown(Fixture.root).recognizedBy == .known(.codeSignature))
        let notSaid = FlowRootProgram(
            session: Fixture.root, path: .known(Self.path), signing: .known(Self.signing), isRuleKnown: false
        )
        #expect(notSaid.recognizedBy == .unknown(.notReported))
        #expect(notSaid.session == Fixture.root)
        #expect(notSaid != FlowRootProgram(
            session: Fixture.root, path: .known(Self.path), signing: .known(Self.signing)
        ))
    }

    @Test func `it is equal by what it says, whichever box holds it`() {
        let one = FlowRootProgram(session: Fixture.root, path: .known(Self.path), signing: .known(Self.signing))
        let same = FlowRootProgram(session: Fixture.root, path: .known(Self.path), signing: .known(Self.signing))
        let others = [
            FlowRootProgram.notKnown(Fixture.root),
            FlowRootProgram(session: MadeSession.root(9), path: .known(Self.path), signing: .known(Self.signing)),
            FlowRootProgram(
                session: Fixture.root, path: .known(ObservedString("/opt/other")), signing: .known(Self.signing)
            ),
            FlowRootProgram(session: Fixture.root, path: .known(Self.path), signing: .unknown(.notReported)),
        ]
        #expect(one == same)
        #expect(one.hashValue == same.hashValue)
        #expect(others.allSatisfy { $0 != one })
        #expect(Set(others + [one, same]).count == others.count + 1)
    }

    /// Tens of thousands of changes can wait to be written, each with who made it.
    @Test func `it takes one word wherever it is held`() {
        #expect(MemoryLayout<FlowRootProgram>.size == MemoryLayout<UnsafeRawPointer>.size)
        #expect(MemoryLayout<FlowRootProgram?>.size == MemoryLayout<UnsafeRawPointer>.size)
    }

    @Test func `nothing of it is printed`() {
        let program = FlowRootProgram(session: Fixture.root, path: .known(Self.path), signing: .known(Self.signing))
        var dumped = ""
        dump(program, to: &dumped)
        for text in ["\(program)", String(reflecting: program), dumped] {
            #expect(!text.contains("example"))
        }
    }

    // MARK: - Of one session, what is known best

    static let known = FlowRootProgram(session: Fixture.root, path: .known(path), signing: .known(signing))
    static let unsigned = FlowRootProgram(session: Fixture.root, path: .known(path), signing: .unknown(.notReported))

    /// Two answers about one session never give two programs: one of them can only know less (actors-and-agents §4).
    @Test func `of two words about one session the one that knows more stands`() {
        let nothing = FlowRootProgram.notKnown(Fixture.root)
        #expect(nothing.completed(by: Self.known) == Self.known)
        #expect(nothing.completed(by: Self.unsigned) == Self.unsigned)
        #expect(Self.unsigned.completed(by: Self.known) == Self.known)
        #expect(Self.known.completed(by: Self.unsigned) == Self.known)
        #expect(Self.known.completed(by: nothing) == Self.known)
        #expect(Self.known.completed(by: nil) == Self.known)
        #expect(nothing.completed(by: nil) == nothing)
    }

    @Test func `what is known of another session's program says nothing`() {
        let other = MadeSession.root(9)
        let program = FlowRootProgram(session: other, path: .known(Self.path), signing: .known(Self.signing))
        #expect(FlowRootProgram.notKnown(Fixture.root).completed(by: program) == .notKnown(Fixture.root))
    }

    @Test func `an attribution's program is its answer's session's`() {
        let answer = Attribution(
            process: Fixture.processKey,
            actor: .session(Fixture.root),
            enclosing: SessionChain.none,
            link: .ancestor(depth: 1),
            walkEnd: .launchd,
            responsibility: .itself
        )
        for other in [nil, FlowRootProgram.notKnown(MadeSession.root(9))] {
            #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
                try FlowAttribution(
                    answer,
                    sessionKind: .agent,
                    rootProgram: other,
                    process: Fixture.process(),
                    rootRunning: .known(true),
                    joinFlags: [],
                    tool: .subjectItself
                )
            })
        }
    }

    /// One session's changes then share one box, whoever's answer each was joined by.
    @Test func `of two that say the same the one already held is used`() {
        let again = FlowRootProgram(session: Fixture.root, path: .known(Self.path), signing: .known(Self.signing))
        #expect(!again.isShared(with: Self.known))
        #expect(again.completed(by: Self.known).isShared(with: Self.known))
    }
}
