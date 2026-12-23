// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// The filters that give a scope: who it names, what narrows it, and the text it prints.
struct CaptureScopeTests {
    typealias Subject = CaptureScope.Subject

    static let claude = Subject.actor(actorID("claude-code"))
    static let codex = Subject.actor(actorID("codex"))
    static let bot = Subject.actor(actorID("example-bot"))

    static func session(_ number: UInt8) -> Subject {
        .session(sessionID(number))
    }

    /// A filter's text, whom its scope names, the parts that narrow it, and the scope's own text when it differs.
    struct Row: CustomTestStringConvertible, Sendable {
        let filter: String
        let subjects: Set<Subject>
        let narrowing: String
        let text: String

        init(_ filter: String, _ subjects: Set<Subject>, narrowing: String = "", text: String? = nil) {
            self.filter = filter
            self.subjects = subjects
            self.narrowing = narrowing
            self.text = text ?? filter
        }

        var testDescription: String {
            filter
        }
    }

    static let accepted: [Row] = [
        // An actor is its registry identifier, however it was written, and prints as that.
        Row("actor:claude-code", [claude]),
        Row("actor:Claude-CODE", [claude], text: "actor:claude-code"),
        Row("actor:\"claude-code\"", [claude], text: "actor:claude-code"),
        Row("actor:example-bot", [bot]),
        Row("actor:claude-code or actor:codex", [claude, codex]),
        // A session is the running sessions of that project. In quotes, a name with other capitals is another project.
        Row("session:acme-api", [session(1), session(2)]),
        Row("session:\"Site\"", [session(4)]),
        Row("actor:claude-code session:acme-api", [session(1)]),
        // An actor in an `and` inside an `or` prints as its identifier too.
        Row(
            "(actor:Claude-Code session:acme-api) or (actor:\"codex\" session:as-root)", [session(1), session(12)],
            text: "actor:claude-code session:acme-api or actor:codex session:as-root"
        ),
        // What the person started as root is their own, and what is not known to be another's counts as theirs.
        Row("session:as-root", [session(12)]),
        Row("session:whose", [session(6)]),
        // The other person's session of the same name is another agent's, so nothing here names it.
        Row("session:site actor:claude-code", [session(3), session(4)]),
        Row("session:\"site\" actor:claude-code", [session(3)]),
        Row(
            "(actor:claude-code session:acme-api) or actor:codex", [codex, session(1)],
            text: "actor:claude-code session:acme-api or actor:codex"
        ),
        Row("(actor:claude-code or actor:codex) session:acme-api", [session(1), session(2)]),
        Row("(actor:claude-code session:site or session:acme-api) actor:codex", [session(2)]),
        // What is known when a connection starts narrows it, in any tree.
        Row("actor:codex host:*.github.com", [codex], narrowing: "host:*.github.com"),
        Row("dir:out actor:codex host:a.example", [codex], narrowing: "dir:out host:a.example"),
        Row("actor:codex address:203.0.113.0/24", [codex], narrowing: "address:203.0.113.0/24"),
        Row("actor:codex port:>=1024", [codex], narrowing: "port:>=1024"),
        Row("actor:codex protocol:tcp protocol:ipv4", [codex], narrowing: "protocol:tcp protocol:ipv4"),
        Row(
            "actor:codex not (host:a.example or port:53) (protocol:udp or protocol:ipv6)", [codex],
            narrowing: "not (host:a.example or port:53) (protocol:udp or protocol:ipv6)"
        ),
    ]

    @Test(arguments: accepted)
    func `a filter that says who, and where they connect, is a scope`(_ row: Row) throws {
        let made = try scope(row.filter)
        #expect(made.subjects == row.subjects)
        #expect(try made.narrowing == parsed(row.narrowing))
        #expect(made.text == row.text)
        // What it prints is a filter that gives the same scope.
        #expect(try scope(row.text) == made)
    }

    /// The row of a program shows the name the program chose. A scope never goes by it.
    @Test func `a program that shows an agent's identifier as its name is not in the scope`() throws {
        let filter = try parsed("actor:claude-code")
        let liar = SampleConnection.with { $0.actor = .known(names("claude-code")) }
        #expect(FilterEvaluator(filter).answer(for: liar) == .yes)
        let made = try CaptureScope(filter, among: SampleCandidates.all)
        #expect(made.subjects == [Self.claude])
        // Nor does the narrowing, which is put to a connection, ask about any name of who made it.
        #expect(made.narrowing.root == nil)
    }

    @Test func `an identifier is only what a registry could hold`() {
        #expect(CaptureActorID("claude-code")?.text == "claude-code")
        #expect(CaptureActorID(String(repeating: "a", count: 64)) != nil)
        for text in [
            "", "Claude", "claude code", "claude_code", "a.b", "a*", "a\"", "a:b", "caf\u{E9}", "\u{212A}", "a\n",
            String(repeating: "a", count: 65),
        ] {
            #expect(CaptureActorID(text) == nil, "\(text.debugDescription)")
        }
    }

    // MARK: One connection

    static func connection(
        _ kind: Observed<CaptureCandidates.Kind>,
        _ login: SampleLogin = .own
    ) -> CaptureCandidates.Connection {
        CaptureCandidates.Connection(
            id: SampleConnection.observed.id, kind: kind, isAnotherPersons: login.isAnotherPersons
        )
    }

    /// What an agent starts with `sudo` runs as root and is still the agent's. Only what is known to be another
    /// person's is refused.
    @Test func `one connection of an agent's or a bot's is a scope with no filter to print, root's included`() throws {
        for kind in [CaptureCandidates.Kind.agent, .bot] {
            for login in [SampleLogin.own, .root, .notKnown] {
                let made = try CaptureScope(Self.connection(.known(kind), login))
                #expect(made.subjects == [.connection(SampleConnection.observed.id)])
                #expect(made.narrowing.root == nil)
                #expect(made.text == nil)
            }
        }
    }

    @Test func `a connection of another person's, or of no agent's, is refused`() {
        for (connection, reason) in [
            (Self.connection(.known(.browser)), CaptureScopeRefusal.Reason.browser),
            (Self.connection(.known(.app)), .notAnAgent),
            (Self.connection(.known(.app), .root), .notAnAgent),
            (Self.connection(.unknown(.notReported)), .notKnown),
            (Self.connection(.known(.agent), .anotherPerson), .anotherAccount),
            (Self.connection(.known(.bot), .anotherPerson), .anotherAccount),
            (Self.connection(.known(.agent), .anotherPersonsRoot), .anotherAccount),
            (Self.connection(.known(.browser), .anotherPerson), .anotherAccount),
        ] {
            #expect(throws: CaptureScopeRefusal(reason, terms: 0 ..< 0)) {
                try CaptureScope(connection)
            }
        }
    }

    // MARK: Printing

    @Test func `nothing a scope holds is printed by accident`() throws {
        let made = try scope("session:acme-api host:secret.example")
        let refused = try #require(try refusal("session:acme-api host:secret.example sent:1"))
        #expect(refused.offer == made)
        let values: [Any] = [made, refused, SampleCandidates.all, SampleCandidates.all.sessions[0]]
        for value in values {
            var dumped = ""
            dump(value, to: &dumped)
            for text in ["\(value)", String(reflecting: value), dumped] {
                #expect(!text.contains("acme") && !text.contains("secret") && !text.contains("Claude"), "\(text)")
            }
        }
    }
}
