// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightExplain
import Testing

/// Who did something: an actor, its session if it has one, what it is called and how far to trust that.
struct SubjectTests {
    // MARK: The sample day's actors

    /// One actor of the copy guide's sample day (§8, "Actors today"), built from what the adapter has.
    struct Actor: Sendable, CustomTestStringConvertible {
        let name: String
        let kind: Subject.Kind
        let build: @Sendable () throws -> Subject

        var testDescription: String {
            "\(name), \(kind)"
        }
    }

    static let sampleActors: [Actor] = [
        Actor(name: "Claude Code", kind: .agent) { try Subjects.registered("Claude Code") },
        Actor(name: "Cursor", kind: .agent) { try Subjects.registered("Cursor", rule: .executablePath) },
        Actor(name: "Codex", kind: .agent) { try Subjects.registered("Codex") },
        Actor(name: "OpenClaw", kind: .bot) { try Subjects.bot("OpenClaw") },
        Actor(name: "Safari", kind: .app) { try Subjects.observed("Safari") },
        Actor(name: "Zoom", kind: .app) { try Subjects.observed("Zoom") },
        Actor(name: "Terminal", kind: .app) { try Subjects.observed("Terminal") },
        Actor(name: "macOS", kind: .system) { try Subjects.system() },
        Actor(name: "a possible agent", kind: .possibleAgent) { try Subjects.observed("tool", kind: .possibleAgent) },
        Actor(name: "a program", kind: .program) { try Subjects.observed("tool", kind: .program) },
        Actor(name: "no one known", kind: .notKnown) {
            try Subject(
                id: ActorID(),
                session: nil,
                kind: .notKnown,
                name: .unnamed,
                basis: Subject.Basis(strength: .none, rule: nil, sessionRootRunning: nil)
            )
        },
    ]

    @Test(arguments: sampleActors)
    func `every actor of the sample day can be made`(_ actor: Actor) throws {
        let subject = try actor.build()
        #expect(subject.kind == actor.kind)
    }

    @Test func `a registered agent keeps its rule, its session and the state of its root`() throws {
        let subject = try Subjects.registered("Claude Code", rule: .executablePath)
        #expect(subject.basis.rule == .executablePath)
        #expect(subject.basis.strength == .observed)
        #expect(subject.session != nil)
        #expect(subject.basis.sessionRootRunning == .known(true))
        guard case let .registered(entry) = subject.name else {
            Issue.record("the name is not the registry's")
            return
        }
        #expect(entry.name.untrusted == "Claude Code")
    }

    // MARK: Unknown stays unknown

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a root that cannot be told to be running stays unknown, with its reason`(_ reason: UnknownReason) throws {
        let subject = try Subjects.registered("Claude Code", rootRunning: .unknown(reason))
        #expect(subject.basis.sessionRootRunning == .unknown(reason))
        #expect(subject.basis.sessionRootRunning?.unknownReason == reason)
        #expect(subject.basis.sessionRootRunning != .known(false))
    }

    @Test func `a root that has ended is known not to be running`() throws {
        let subject = try Subjects.registered("Claude Code", rootRunning: .known(false))
        #expect(subject.basis.sessionRootRunning == .known(false))
    }

    // MARK: Refusals

    /// A subject whose parts contradict each other, and the refusal that says so.
    struct Contradiction: Sendable, CustomTestStringConvertible {
        let what: String
        let refusal: InputRefusal
        let build: @Sendable () throws -> Subject

        var testDescription: String {
            what
        }
    }

    static func subject(
        session: SessionID? = nil,
        kind: Subject.Kind,
        name: Subject.Name,
        rule: MatchRule? = nil,
        running: Observed<Bool>? = nil
    ) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: session,
            kind: kind,
            name: name,
            basis: Subject.Basis(strength: .observed, rule: rule, sessionRootRunning: running)
        )
    }

    static let contradictions: [Contradiction] = [
        Contradiction(what: "macOS with a name", refusal: .nameDoesNotFitKind) {
            try subject(kind: .system, name: .observed(ObservedString("macOS")))
        },
        Contradiction(what: "no one known with a name", refusal: .nameDoesNotFitKind) {
            try subject(kind: .notKnown, name: .observed(ObservedString("x")))
        },
        Contradiction(what: "an app with no name", refusal: .nameDoesNotFitKind) {
            try subject(kind: .app, name: .unnamed)
        },
        Contradiction(what: "an agent with no name", refusal: .nameDoesNotFitKind) {
            try subject(kind: .agent, name: .unnamed)
        },
        Contradiction(what: "a program the registry names", refusal: .nameDoesNotFitKind) {
            try subject(
                kind: .program,
                name: .registered(BundledRegistry.entry(named: "Codex")),
                rule: .codeSignature
            )
        },
        Contradiction(what: "a possible agent the registry names", refusal: .nameDoesNotFitKind) {
            try subject(
                kind: .possibleAgent,
                name: .registered(BundledRegistry.entry(named: "Codex")),
                rule: .codeSignature
            )
        },
        Contradiction(what: "a registered name with no rule", refusal: .ruleDoesNotMatchName) {
            try subject(kind: .app, name: .registered(BundledRegistry.entry(named: "Cursor")))
        },
        Contradiction(what: "an observed name with a rule", refusal: .ruleDoesNotMatchName) {
            try subject(kind: .app, name: .observed(ObservedString("Zoom")), rule: .codeSignature)
        },
        Contradiction(what: "an unnamed subject with a rule", refusal: .ruleDoesNotMatchName) {
            try subject(kind: .system, name: .unnamed, rule: .executablePath)
        },
        Contradiction(what: "an app in a session", refusal: .sessionNotForKind) {
            try subject(
                session: SessionID(),
                kind: .app,
                name: .observed(ObservedString("Zoom")),
                running: .known(true)
            )
        },
        Contradiction(what: "a possible agent in a session", refusal: .sessionNotForKind) {
            try subject(
                session: SessionID(),
                kind: .possibleAgent,
                name: .observed(ObservedString("tool")),
                running: .known(true)
            )
        },
        Contradiction(what: "macOS in a session", refusal: .sessionNotForKind) {
            try subject(session: SessionID(), kind: .system, name: .unnamed, running: .known(true))
        },
        Contradiction(what: "a session with no fact about its root", refusal: .sessionAndRootStateDisagree) {
            try subject(session: SessionID(), kind: .bot, name: .observed(ObservedString("OpenClaw")))
        },
        Contradiction(what: "a fact about a root with no session", refusal: .sessionAndRootStateDisagree) {
            try subject(kind: .agent, name: .observed(ObservedString("Tool")), running: .known(true))
        },
        Contradiction(what: "an unknown fact about a root with no session", refusal: .sessionAndRootStateDisagree) {
            try subject(kind: .agent, name: .observed(ObservedString("Tool")), running: .unknown(.notReported))
        },
    ]

    @Test(arguments: contradictions)
    func `a subject whose parts contradict each other is refused`(_ example: Contradiction) {
        #expect(throws: example.refusal) { try example.build() }
    }

    @Test func `an agent a person confirmed, which the registry does not name, has an observed name`() throws {
        let subject = try Self.subject(
            session: SessionID(),
            kind: .agent,
            name: .observed(ObservedString("Home-made agent")),
            running: .known(true)
        )
        #expect(subject.kind == .agent)
        #expect(subject.basis.rule == nil)
    }

    // MARK: Printing

    @Test func `printing a subject shows no name`() throws {
        let secret = "do-not-print-this-program"
        let subjects = try [
            Self.subject(kind: .app, name: .observed(ObservedString(secret))),
            Subjects.registered("Claude Code"),
        ]
        for subject in subjects {
            var dumped = ""
            dump(subject, to: &dumped)
            #expect(String(describing: subject) == "<subject>")
            #expect(String(reflecting: subject) == "<subject>")
            #expect("\(subject)" == "<subject>")
            #expect(!dumped.contains(secret))
            #expect(!dumped.contains("Claude"))
            #expect(Mirror(reflecting: subject).children.isEmpty)
        }
    }

    @Test func `printing a name shows no text`() throws {
        let names: [Subject.Name] = try [
            .observed(ObservedString("do-not-print-this-program")),
            .registered(BundledRegistry.entry(named: "Claude Code")),
            .unnamed,
        ]
        for name in names {
            var dumped = ""
            dump(name, to: &dumped)
            #expect(String(describing: name) == "<subject name>")
            #expect(!dumped.contains("do-not-print"))
            #expect(!dumped.contains("Claude"))
        }
    }
}
