// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// The filters that give no scope: each with its reason, the terms it is about, and what may be offered instead.
struct CaptureScopeRefusalTests {
    typealias Reason = CaptureScopeRefusal.Reason

    /// A filter's text and why it is refused.
    struct Row: CustomTestStringConvertible, Sendable {
        let filter: String
        let reason: Reason
        /// The part of the text the refusal marks, or the text of the scope it offers.
        let expected: String?

        init(_ filter: String, _ reason: Reason, _ expected: String?) {
            self.filter = filter
            self.reason = reason
            self.expected = expected
        }

        var testDescription: String {
            filter
        }
    }

    /// Each with the part of the text it marks.
    static let refused: [Row] = [
        // Nobody named: it would record everyone, browsers and other people's programs included.
        Row("host:github.com", .nobodyNamed, "host:github.com"),
        Row("address:203.0.113.7 port:443", .nobodyNamed, "address:203.0.113.7 port:443"),
        Row("not (host:a.example or dir:in)", .nobodyNamed, "host:a.example or dir:in"),
        // Everyone but someone.
        Row("not actor:claude-code", .everyoneExcept, "actor:claude-code"),
        Row("actor:claude-code not session:site", .everyoneExcept, "session:site"),
        Row("not not actor:claude-code", .everyoneExcept, "actor:claude-code"),
        Row("not (host:a.example actor:claude-code)", .everyoneExcept, "actor:claude-code"),
        Row("not actor:nobody-known", .everyoneExcept, "actor:nobody-known"),
        // Who or where.
        Row("actor:codex or host:a.example", .whoOrWhere, "actor:codex or host:a.example"),
        Row(
            "dir:out ((actor:codex host:a.example) or (actor:claude-code host:b.example))", .whoOrWhere,
            "actor:codex host:a.example) or (actor:claude-code host:b.example"
        ),
        Row("(session:site dir:in) or actor:codex", .whoOrWhere, "session:site dir:in) or actor:codex"),
        // Known only later, or never settled by a connection's record.
        Row("actor:codex sent:>1MB", .knownLater(.sent), "sent:>1MB"),
        Row("actor:codex received:1", .knownLater(.received), "received:1"),
        Row("actor:codex bytes:>=1GB", .knownLater(.bytes), "bytes:>=1GB"),
        Row("actor:codex duration:<1s", .knownLater(.duration), "duration:<1s"),
        Row("actor:codex verdict:held", .knownLater(.verdict), "verdict:held"),
        Row("actor:codex rule:x", .knownLater(.rule), "rule:x"),
        Row("actor:codex not tls:1.3", .knownLater(.tls), "tls:1.3"),
        Row("actor:codex (host:a.example or has:host)", .knownLater(.has), "has:host"),
        // Text nothing names, and names and numbers that do not hold still.
        Row("actor:codex api", .plainText, "api"),
        Row("\"claude-code\"", .plainText, "\"claude-code\""),
        Row("process:node", .programsOwnName, "process:node"),
        Row("actor:codex not process:node", .programsOwnName, "process:node"),
        Row("actor:codex pid:47102", .reusedNumber, "pid:47102"),
        Row("actor:claude*", .wildcard(.actor), "actor:claude*"),
        Row("actor:codex session:*api", .wildcard(.session), "session:*api"),
        // An actor is one the registry names.
        Row("actor:\"Claude Code\"", .unknownActor(suggestion: actorID("claude-code")), "actor:\"Claude Code\""),
        Row(
            "actor:Codex or actor:\"claude code\"", .unknownActor(suggestion: actorID("claude-code")),
            "actor:\"claude code\""
        ),
        Row("actor:\"Claude-Code\"", .unknownActor(suggestion: nil), "actor:\"Claude-Code\""),
        Row("actor:node", .unknownActor(suggestion: nil), "actor:node"),
        Row("actor:Twin", .unknownActor(suggestion: nil), "actor:Twin"),
        // A name is never answered with a hint that would be refused in its turn.
        Row("actor:\"Example Browser\"", .unknownActor(suggestion: nil), "actor:\"Example Browser\""),
        Row("actor:\"By Path\"", .unknownActor(suggestion: nil), "actor:\"By Path\""),
        Row("actor:by-path", .notVerified, "actor:by-path"),
        Row("actor:example-browser", .browser, "actor:example-browser"),
        Row("actor:codex or actor:example-browser", .browser, "actor:example-browser"),
        Row("actor:example-browser host:a.example", .browser, "actor:example-browser"),
        // A browser is refused as one, however Sight recognizes it.
        Row("actor:browser-by-path", .browser, "actor:browser-by-path"),
        Row("actor:example-app", .notAnAgent, "actor:example-app"),
        Row("actor:unsettled", .notKnown, "actor:unsettled"),
        // A session is one that is running, not another person's, and recognized for sure.
        Row("session:nowhere", .unknownSession, "session:nowhere"),
        Row("session:\"ACME-API\"", .unknownSession, "session:\"ACME-API\""),
        Row("session:long", .unknownSession, "session:long"),
        Row("dir:out session:theirs", .anotherAccount, "session:theirs"),
        Row("session:site", .anotherAccount, "session:site"),
        Row("session:their-path", .anotherAccount, "session:their-path"),
        Row("session:their-root", .anotherAccount, "session:their-root"),
        Row("session:by-path port:1", .notVerified, "session:by-path"),
        // Nobody is both.
        Row("actor:codex actor:claude-code", .nobodyInCommon, "actor:codex actor:claude-code"),
        Row("actor:example-bot dir:in session:acme-api", .nobodyInCommon, "actor:example-bot dir:in session:acme-api"),
        // The first from the left is the one said.
        Row("sent:1 process:node", .knownLater(.sent), "sent:1"),
        Row("process:node sent:1", .programsOwnName, "process:node"),
        Row("host:a.example not actor:codex pid:1", .everyoneExcept, "actor:codex"),
    ]

    @Test(arguments: refused)
    func `a filter a scope cannot hold is refused with its reason and its place`(_ row: Row) throws {
        let filter = try parsed(row.filter)
        let found = try #require(try refusal(row.filter), "it is a scope")
        #expect(found.reason == row.reason)
        let range = try #require(filter.range(ofTerms: found.terms, in: row.filter))
        #expect(String(row.filter[range]) == row.expected)
    }

    /// Every protocol word: the four a connection's own record settles when it starts, and the rest.
    @Test func `a protocol is in a scope only when a connection's start says it`() throws {
        for value in FilterProtocol.allCases {
            let found = try refusal("actor:codex protocol:\(value.rawValue)")
            let isKnownAtStart = [.tcp, .udp, .ipv4, .ipv6].contains(value)
            #expect(found?.reason == (isKnownAtStart ? nil : .knownLater(.protocol)), "\(value)")
        }
    }

    @Test func `an empty filter names nobody, and has no place to mark`() throws {
        let found = try #require(try refusal(""))
        #expect(found == CaptureScopeRefusal(.nobodyNamed, terms: 0 ..< 0))
        #expect(try parsed("").range(ofTerms: found.terms, in: "") == nil)
    }

    @Test func `a filter for packets gives no scope`() throws {
        let filter = try parsed("actor:codex not (port:443 or dir:in)", for: .packets)
        #expect(throws: CaptureScopeRefusal(.notConnections, terms: 0 ..< 3)) {
            try CaptureScope(filter, among: SampleCandidates.all)
        }
    }

    /// The parser makes no such tree. One made another way is refused, and who it names is not lost among the places.
    @Test func `an and inside an and that says who and where is refused`() throws {
        let inner = try #require(try parsed("actor:codex host:a.example").root)
        let outer = try #require(try parsed("actor:claude-code").root)
        let filter = Filter(subject: .connections, root: .all([outer, inner]))
        #expect(throws: CaptureScopeRefusal(.whoOrWhere, terms: 1 ..< 3)) {
            try CaptureScope(filter, among: SampleCandidates.all)
        }
    }

    @Test func `with no actors and no sessions nobody can be named`() throws {
        let none = CaptureCandidates(actors: [], sessions: [])
        #expect(try refusal("actor:claude-code", among: none)?.reason == .unknownActor(suggestion: nil))
        #expect(try refusal("session:acme-api", among: none)?.reason == .unknownSession)
    }

    /// The caller may hold an identifier twice. What one of them refuses is refused.
    @Test func `an actor listed twice is refused if either is`() throws {
        let byPath = SampleCandidates.actor("claude-code", "Claude Code", signed: false)
        for actors in [[SampleCandidates.claude, byPath], [byPath, SampleCandidates.claude]] {
            let twice = CaptureCandidates(actors: actors, sessions: [])
            #expect(try refusal("actor:claude-code", among: twice)?.reason == .notVerified)
            #expect(try refusal("actor:\"Claude Code\"", among: twice)?.reason == .unknownActor(suggestion: nil))
        }
    }

    // MARK: What is offered instead

    /// Each with the text of the wider scope it offers, or `nil` for none.
    static let offers: [Row] = [
        Row("actor:claude-code sent:>100KB", .knownLater(.sent), "actor:claude-code"),
        Row(
            "actor:Claude-Code sent:>100KB host:a.example duration:>1s", .knownLater(.sent),
            "actor:claude-code host:a.example"
        ),
        // The whole of what stands beside the rest goes, never one side of an `or`.
        Row("actor:codex (host:a.example or sent:1)", .knownLater(.sent), "actor:codex"),
        Row("actor:codex dir:out not (tls:1.3 port:443)", .knownLater(.tls), "actor:codex dir:out"),
        Row("(actor:codex or verdict:held) actor:claude-code", .knownLater(.verdict), "actor:claude-code"),
        // Nothing is left to say who, or what is left is refused for another reason. The first reason stands.
        Row("sent:>1MB", .knownLater(.sent), nil),
        Row("sent:>1MB host:a.example", .knownLater(.sent), nil),
        Row("actor:codex or sent:1", .knownLater(.sent), nil),
        Row("sent:1 actor:codex process:node", .knownLater(.sent), nil),
        Row("sent:1 actor:example-browser", .knownLater(.sent), nil),
        Row("sent:1 not actor:codex", .knownLater(.sent), nil),
        Row("sent:1 session:theirs", .knownLater(.sent), nil),
        // Only a term known later is ever left out.
        Row("actor:codex process:node", .programsOwnName, nil),
        Row("actor:codex pid:1 sent:1", .reusedNumber, nil),
        Row("actor:codex api", .plainText, nil),
        Row("actor:\"Claude Code\" sent:>100KB", .unknownActor(suggestion: actorID("claude-code")), nil),
    ]

    @Test(arguments: offers)
    func `a wider scope is offered, by its own text, and never taken`(_ row: Row) throws {
        let found = try #require(try refusal(row.filter), "it is a scope")
        #expect(found.reason == row.reason)
        #expect(found.offer?.text == row.expected)
        if let text = row.expected {
            #expect(try scope(text) == found.offer)
        }
    }

    // MARK: Places

    @Test func `the terms of a refusal are found in any text of the same filter`() throws {
        let typed = "actor:codex  and ( host:A.example or\tnot port:>=443 )"
        let filter = try parsed(typed)
        for (terms, marked) in [
            (0 ..< 1, "actor:codex"), (1 ..< 2, "host:A.example"), (2 ..< 3, "port:>=443"),
            (1 ..< 3, "host:A.example or\tnot port:>=443"),
            (0 ..< 3, "actor:codex  and ( host:A.example or\tnot port:>=443"),
        ] {
            let range = try #require(filter.range(ofTerms: terms, in: typed))
            #expect(typed[range] == marked)
        }
        let printed = filter.text
        #expect(try printed[#require(filter.range(ofTerms: 1 ..< 2, in: printed))] == "host:a.example")
        let beside = "👍🏽 \"e\u{301}\" port:1"
        #expect(try beside[#require(parsed(beside).range(ofTerms: 2 ..< 3, in: beside))] == "port:1")
        // Another filter's text, no filter's text, terms it does not have, and no terms.
        #expect(filter.range(ofTerms: 0 ..< 1, in: "actor:codex") == nil)
        #expect(filter.range(ofTerms: 0 ..< 1, in: "a \"") == nil)
        for terms in [2 ..< 4, 3 ..< 4, -1 ..< 1, 0 ..< 0, 3 ..< 3] {
            #expect(filter.range(ofTerms: terms, in: typed) == nil, "\(terms)")
        }
    }
}
