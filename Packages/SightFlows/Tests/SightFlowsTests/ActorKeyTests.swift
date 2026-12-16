// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// The one rule that keys an actor, for every case of `AttributedActor`, and the actor's kind and fallback name.
@Suite("Actor keys")
struct ActorKeyTests {
    @Test func `an agent's session keys on its registry key, whatever its root and rule`() {
        let key = ActorKey(of: .session(Fixture.root))
        #expect(key.kind == .registryAgent)
        #expect(key.payload == Array("example-agent".utf8))
        #expect(!key.isTruncated)
        let otherRoot = SessionRoot(
            process: ProcessKey(pid: 77, startMicroseconds: 5),
            agent: AgentKey(rawValue: "example-agent"),
            rule: .executablePath
        )
        #expect(ActorKey(of: .session(otherRoot)) == key)
    }

    @Test func `an app keys on its bundle's location, a program on its path`() {
        let app = ActorKey(of: .app(bundlePath: Fixture.appPath))
        #expect(app.kind == .appBundle)
        #expect(app.payload == Array("/Applications/Example Editor.app".utf8))
        let program = ActorKey(of: .program(path: Fixture.programPath))
        #expect(program.kind == .programPath)
        #expect(program.payload == Array("/opt/example/bin/example-tool".utf8))
        #expect(ActorKey(of: .program(path: Fixture.appPath)) != app, "the same text is another actor by its kind")
    }

    @Test func `macOS is one actor, and not known keys on its reason`() {
        #expect(ActorKey(of: .system) == ActorKey(of: .system))
        #expect(ActorKey(of: .system).payload.isEmpty)
        let notCovered = ActorKey(of: .notKnown(.notCovered))
        let notReported = ActorKey(of: .notKnown(.notReported))
        #expect(notCovered.kind == .notKnown)
        #expect(notCovered.payload == [1])
        #expect(notReported.payload == [2])
        #expect(notCovered != notReported)
    }

    @Test func `a cut path and a whole one are two actors`() {
        let long = String(repeating: "a", count: ObservedString.byteLimit)
        let whole = ActorKey(of: .program(path: ObservedString("/" + long.dropFirst())))
        let cut = ActorKey(of: .program(path: ObservedString("/" + long)))
        #expect(!whole.isTruncated)
        #expect(cut.isTruncated)
        #expect(whole.payload.count == ObservedString.byteLimit)
        #expect(whole != cut)
    }

    @Test(arguments: [
        AttributedActor.session(Fixture.root),
        .app(bundlePath: Fixture.appPath),
        .system,
        .program(path: Fixture.programPath),
        .program(path: ObservedString("/" + String(repeating: "é", count: 3000))),
        .notKnown(.notCovered),
        .notKnown(.notReported),
    ])
    func `every key reads back from its stored parts`(_ actor: AttributedActor) throws {
        let key = ActorKey(of: actor)
        let kind = try ActorKey.Kind(code: key.kind.code)
        let read = try ActorKey(kind: kind, payload: key.payload, isTruncated: key.isTruncated)
        #expect(read == key)
    }

    /// A stored key's parts.
    struct Stored: Sendable {
        let kind: ActorKey.Kind
        let payload: [UInt8]
        let cut: Bool

        init(_ kind: ActorKey.Kind, _ payload: [UInt8], cut: Bool = false) {
            self.kind = kind
            self.payload = payload
            self.cut = cut
        }
    }

    static let malformed: [Stored] = [
        Stored(.system, [1]),
        Stored(.system, [], cut: true),
        Stored(.notKnown, []),
        Stored(.notKnown, [0]),
        Stored(.notKnown, [4]),
        Stored(.notKnown, [3]),
        Stored(.notKnown, [1, 2]),
        Stored(.registryAgent, Array("example-agent".utf8), cut: true),
        Stored(.registryAgent, [0xFF, 0xFE]),
        Stored(.programPath, [0xC3]),
        Stored(.appBundle, Array(repeating: UInt8(ascii: "a"), count: ObservedString.byteLimit + 1), cut: true),
    ]

    @Test(arguments: malformed)
    func `stored bytes that do not fit their kind are refused`(_ stored: Stored) {
        #expect(Fixture.refuses(.malformedKey) { () throws(FlowValueRefusal) in
            try ActorKey(kind: stored.kind, payload: stored.payload, isTruncated: stored.cut)
        })
    }

    @Test func `agent keys are compared by their bytes`() {
        let base = ActorKey(of: .session(Fixture.root))
        let sameLength = SessionRoot(
            process: Fixture.rootKey,
            agent: AgentKey(rawValue: "example-agenx"),
            rule: .codeSignature
        )
        #expect(ActorKey(of: .session(sameLength)) != base, "the same length with one byte changed")
        let (composed, decomposed) = (Fixture.composedRoot, Fixture.decomposedRoot)
        #expect(composed.agent.rawValue == decomposed.agent.rawValue, "Swift's text calls them equal")
        #expect(ActorKey(of: .session(composed)) != ActorKey(of: .session(decomposed)))
    }

    @Test func `the actor's kind follows the key, and a bot only when the registry says so`() {
        #expect(FlowActor(of: .session(Fixture.root), sessionKind: .bot).kind == .bot)
        #expect(FlowActor(of: .session(Fixture.root), sessionKind: .agent).kind == .agent)
        #expect(FlowActor(of: .session(Fixture.root), sessionKind: nil).kind == .agent)
        #expect(FlowActor(of: .app(bundlePath: Fixture.appPath), sessionKind: .bot).kind == .app)
        #expect(FlowActor(of: .program(path: Fixture.programPath), sessionKind: nil).kind == .program)
        #expect(FlowActor(of: .system, sessionKind: nil).kind == .system)
        #expect(FlowActor(of: .notKnown(.notReported), sessionKind: nil).kind == .notKnown)
    }

    @Test func `an app reads by its folder's name without .app, a program by its file's name`() {
        let app = FlowActor(of: .app(bundlePath: ObservedString("/Applications/Example Editor.APP")), sessionKind: nil)
        #expect(app.fallbackName?.text.untrusted == "Example Editor")
        #expect(app.fallbackName?.isTruncated == false)
        let program = FlowActor(of: .program(path: Fixture.programPath), sessionKind: nil)
        #expect(program.fallbackName?.text.untrusted == "example-tool")
        let bare = FlowActor(of: .app(bundlePath: ObservedString("/Applications/.app")), sessionKind: nil)
        #expect(bare.fallbackName?.text.untrusted == ".app", "with nothing before it, .app is the name")
        let slash = FlowActor(of: .program(path: ObservedString("/opt/example/")), sessionKind: nil)
        #expect(slash.fallbackName == nil)
        for actor in [AttributedActor.session(Fixture.root), .system, .notKnown(.notCovered)] {
            #expect(FlowActor(of: actor, sessionKind: nil).fallbackName == nil)
        }
    }

    @Test func `a registry agent reads by the name the registry gave, and only a session takes one`() throws {
        let named = FlowActor(of: .session(Fixture.root), sessionKind: .agent, registryName: ObservedString("Example"))
        #expect(named.fallbackName == ActorFallbackName(text: ObservedString("Example"), isTruncated: false))
        let read = try FlowActor(key: named.key, kind: named.kind, fallbackName: named.fallbackName)
        #expect(read == named)
        let program = FlowActor(
            of: .program(path: Fixture.programPath),
            sessionKind: nil,
            registryName: ObservedString("Example")
        )
        #expect(program.fallbackName?.text.untrusted == "example-tool", "a program keeps its own name")
        for actor in [AttributedActor.system, .notKnown(.notCovered)] {
            let made = FlowActor(of: actor, sessionKind: nil, registryName: ObservedString("Example"))
            #expect(made.fallbackName == nil)
        }
    }

    @Test func `a name from a cut path is marked cut`() {
        let path = ObservedString("/" + String(repeating: "b", count: ObservedString.byteLimit + 10))
        let actor = FlowActor(of: .program(path: path), sessionKind: nil)
        #expect(actor.fallbackName?.isTruncated == true)
    }

    @Test func `a stored actor whose kind or name does not fit its key is refused`() throws {
        let program = ActorKey(of: .program(path: Fixture.programPath))
        let name = ActorFallbackName(text: ObservedString("example-tool"), isTruncated: false)
        _ = try FlowActor(key: program, kind: .possibleAgent, fallbackName: name)
        #expect(Fixture.refuses(.kindDoesNotFitKey) { () throws(FlowValueRefusal) in
            try FlowActor(key: program, kind: .agent, fallbackName: name)
        })
        #expect(Fixture.refuses(.kindDoesNotFitKey) { () throws(FlowValueRefusal) in
            try FlowActor(key: ActorKey(of: .system), kind: .system, fallbackName: name)
        })
        #expect(Fixture.refuses(.kindDoesNotFitKey) { () throws(FlowValueRefusal) in
            try FlowActor(key: ActorKey(of: .session(Fixture.root)), kind: .app, fallbackName: nil)
        })
        #expect(Fixture.refuses(.kindDoesNotFitKey) { () throws(FlowValueRefusal) in
            try FlowActor(key: ActorKey(of: .notKnown(.notCovered)), kind: .program, fallbackName: nil)
        })
        #expect(Fixture.refuses(.kindDoesNotFitKey) { () throws(FlowValueRefusal) in
            try FlowActor(key: ActorKey(of: .notKnown(.notCovered)), kind: .notKnown, fallbackName: name)
        })
        _ = try FlowActor(key: ActorKey(of: .session(Fixture.root)), kind: .bot, fallbackName: name)
    }

    @Test func `every kind fits exactly the keys the rule or a later answer gives it`() {
        for kind in ActorKind.allCases {
            for key in ActorKey.Kind.allCases {
                let ruled = ActorKind(of: key, sessionKind: nil) == kind
                    || ActorKind(of: key, sessionKind: .bot) == kind
                let later = kind == .possibleAgent && (key == .appBundle || key == .programPath)
                #expect(kind.fits(key) == (ruled || later), "\(kind) and \(key)")
            }
        }
    }
}
