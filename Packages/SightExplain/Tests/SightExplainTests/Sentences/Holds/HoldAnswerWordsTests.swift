// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What each control of the hold prompt says it does, and why one is missing, for every combination of answers a
/// prompt can offer. `HoldScopeStepTests` has the step that adds to the scope.
struct HoldAnswerWordsTests {
    // MARK: Every combination

    /// Every actor, destination, direction and reason that changes what can be answered.
    static func actors() throws -> [HeldActor] {
        try [
            .agent(), .agent(policy: .unknown(.notReported), named: .unknown(.notReported)),
            .agent(rootRunning: .known(false)), .app(), .app(signed: false), .app("Safari", isBrowser: true),
            .system(), .system(.remembered), .program(), .notKnown(),
        ]
    }

    static let destinations: [FlowDestination] = {
        let directions: [Observed<Direction>] = [.known(.outbound), .known(.inbound), .unknown(.notReported)]
        return directions.flatMap { direction in
            [
                HeldPlaces.host("files.drop.example", direction), HeldPlaces.host("api.code.example", direction),
                HeldPlaces.host("someone.pages.code-host.example", direction),
                HeldPlaces.host("cdn_1.shared.example", direction),
                HeldPlaces.to([("cdn_1.shared.example", .flow)], at: nil, direction), HeldPlaces.to([], direction),
                HeldPlaces.to([("claimed.example", .tlsClientHello)], direction),
                HeldPlaces.thisMac(5432, direction), HeldPlaces.to(at: nil, direction),
            ]
        }
    }()

    static let reasons: [ReasonCode] = [
        .inScopeNew, .scored, .onNewFloor, .destinationNotKnown, .rule, .alwaysAsk, .outerSession,
    ]

    /// For every prompt a queue can give: a control for each answer it offers and for no other, a pause exactly where
    /// one can cover the actor, a line that says why where a lasting answer is missing, and no word for an answer that
    /// is not there.
    @Test func `every prompt has a control for each answer it offers, and for no other`() throws {
        var reached: Set<[HoldChoice]> = []
        for who in try Self.actors() {
            for destination in Self.destinations {
                for reason in Self.reasons {
                    var words = HoldWords(who)
                    words.hold(destination, reason: reason)
                    try reached.insert(Self.check(words))
                    words.giveUp()
                    try reached.insert(Self.check(words))
                }
            }
        }
        // All eight that Keep stopped can stand with.
        #expect(reached.count == 8)
    }

    static func check(_ words: HoldWords) throws -> [HoldChoice] {
        let prompt = try #require(words.queue.prompt)
        let text = try words.text()
        let comment = Comment(rawValue: "\(words.who), \(prompt.first.reason), \(prompt.choices)")
        #expect(text.hold == prompt.hold)
        #expect(text.choices.map(\.choice) == prompt.choices.filter { $0 != .addToScope }, comment)
        #expect((text.scopeStep != nil) == prompt.choices.contains(.addToScope), comment)
        #expect((text.pause != nil) == (prompt.owner != nil), comment)
        checkLimit(text.limit?.text, prompt: prompt, hasSession: words.who.subject.session != nil, comment)
        return prompt.choices
    }

    /// The line that says why stands exactly where the person could wonder: an answer is missing that this actor can
    /// have, unless the program gave up and there is no more to say. It never offers what is not there.
    static func checkLimit(_ limit: String?, prompt: HoldPrompt, hasSession: Bool, _ comment: Comment) {
        let isScopeMissing = !prompt.choices.contains(.addToScope)
        let isSessionMissing = hasSession && !prompt.choices.contains(.allowForSession)
        if !isScopeMissing, !isSessionMissing {
            #expect(limit == nil, comment)
        } else if prompt.choices.contains(.allowOnce) {
            #expect(limit != nil, comment)
        }
        guard let limit else { return }
        if limit.contains("allow it once") {
            #expect(prompt.choices == [.keepStopped, .allowOnce], comment)
        }
        if limit.contains("you can add") {
            #expect(!isScopeMissing, comment)
        }
        if limit.contains("wouldn't change that") {
            #expect(isScopeMissing, comment)
        }
    }

    // MARK: Why one is missing

    /// A hold, and the line under its answers.
    struct Limited {
        let who: HeldActor
        let place: FlowDestination
        let reason: ReasonCode
        let limit: String?

        init(_ who: HeldActor, _ place: FlowDestination, _ reason: ReasonCode, _ limit: String?) {
            self.who = who
            self.place = place
            self.reason = reason
            self.limit = limit
        }
    }

    static let everything = "A lasting answer would cover everything at this address, so Sight can only allow it once."
    static let noName = "Sight can't make a lasting answer for this name, so it can only allow it once."
    static let noPlace = "Sight can't see where this goes, so it can only allow it once."
    static let noSide = "Sight can't tell which side opened this, so it can only allow it once."
    static let noProgram = "Sight can't be sure which program this is, so it can only allow it once."
    static let port = "Sight can't allow one port of this Mac for a session, but you can add it to the scope."
    static let incoming = "Sight can't allow incoming connections for a session, but you can add this to the scope."
    static let rule = "A rule you set holds this, so adding it to the scope wouldn't change that."
    static let ask = "It's on the Always ask list, so adding it to the scope wouldn't change that."
    static let outer =
        "It was started in a session whose limits apply too, so adding it to the scope wouldn't change that."

    static func limits() throws -> [Limited] {
        let agent = try HeldActor.agent()
        let app = try HeldActor.app()
        let inbound = HeldPlaces.host("files.drop.example", .known(.inbound))
        let eitherSide = HeldPlaces.host("files.drop.example", .unknown(.notReported))
        return try [
            Limited(agent, HeldPlaces.drop, .scored, nil),
            Limited(app, HeldPlaces.drop, .scored, nil),
            Limited(agent, HeldPlaces.unusable, .scored, everything),
            Limited(agent, HeldPlaces.unusable, .rule, everything),
            Limited(agent, HeldPlaces.unusableNowhere, .scored, noName),
            Limited(agent, HeldPlaces.nowhere, .scored, noPlace),
            Limited(agent, HeldPlaces.nowhere, .alwaysAsk, noPlace),
            Limited(agent, eitherSide, .scored, noSide),
            Limited(app, eitherSide, .rule, noSide),
            Limited(.app(signed: false), HeldPlaces.drop, .rule, noProgram),
            Limited(.program(), HeldPlaces.drop, .rule, noProgram),
            Limited(.system(.remembered), HeldPlaces.thisMac(), .rule, noProgram),
            Limited(agent, HeldPlaces.thisMac(), .scored, port),
            Limited(app, HeldPlaces.thisMac(), .scored, nil),
            Limited(agent, inbound, .scored, incoming),
            Limited(app, inbound, .scored, nil),
            Limited(agent, HeldPlaces.thisMac(5432, .known(.inbound)), .scored, incoming),
            Limited(agent, HeldPlaces.drop, .rule, rule),
            Limited(app, HeldPlaces.drop, .rule, rule),
            Limited(agent, HeldPlaces.thisMac(), .rule, rule),
            Limited(agent, inbound, .rule, rule),
            Limited(agent, HeldPlaces.drop, .alwaysAsk, ask),
            Limited(agent, HeldPlaces.drop, .outerSession, outer),
        ]
    }

    @Test func `one line says why an answer is missing`() throws {
        for row in try Self.limits() {
            let text = try HoldWords.text(row.who, to: row.place, reason: row.reason)
            #expect(text.limit?.text == row.limit, "\(row.who), \(row.reason)")
        }
    }

    // MARK: Keep stopped and Allow once

    static let sent = HoldAmount.midFlow(alreadySent: 9, attempted: .known(1))
    static let beforeAny = HoldAmount.midFlow(alreadySent: 0, attempted: .known(1))

    @Test func `nothing leaves is said only when nothing had`() throws {
        for amount in [HoldAmount.atStart, Self.beforeAny] {
            let words = try HoldWords.text(.agent(), amount).consequence(.keepStopped)
            #expect(words == "Nothing leaves. Claude Code keeps working.")
        }
        let more = "Nothing more leaves. Claude Code keeps working."
        #expect(try HoldWords.text(.agent(), Self.sent).consequence(.keepStopped) == more)
        // What a flow that closed had sent has left all the same.
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.drop, Self.sent)
        words.giveUp()
        #expect(try words.text().consequence(.keepStopped) == more)
    }

    @Test func `the words of Allow once say what goes through, and how many`() throws {
        let next = " The next one is held again."
        let upload = try HoldWords.text(.agent(), Self.beforeAny).consequence(.allowOnce)
        #expect(upload == "This upload goes through." + next)
        for amount in [HoldAmount.atStart, .midFlow(alreadySent: 0, attempted: .known(0))] {
            let words = try HoldWords.text(.agent(), amount).consequence(.allowOnce)
            #expect(words == "This connection goes through." + next)
        }
        var words = try HoldWords(.agent())
        for _ in 0 ..< 3 {
            words.hold(HeldPlaces.drop, Self.beforeAny)
        }
        #expect(try words.text().consequence(.allowOnce) == "These 3 connections go through." + next)
    }

    // MARK: Allow for this session

    /// What is known of a session, and what its answer says, for a host nobody lists and for a service's.
    struct Lasting {
        let who: HeldActor
        let words: String
        let forHost: String
        let detail: String?
    }

    static func lasting() throws -> [Lasting] {
        try [
            Lasting(
                who: .agent(),
                words: "Allowed until Claude Code stops working in acme-api.",
                forHost: "Allows api.code.example until Claude Code stops working in acme-api.",
                detail: "At most 24 hours."
            ),
            Lasting(
                who: .agent(named: .unknown(.notReported)),
                words: "Allowed until this session of Claude Code ends.",
                forHost: "Allows api.code.example until this session of Claude Code ends.",
                detail: "At most 24 hours."
            ),
            Lasting(
                who: .agent(rootRunning: .unknown(.notReported)),
                words: "Allowed until this session of Claude Code ends.",
                forHost: "Allows api.code.example until this session of Claude Code ends.",
                detail: "At most 24 hours."
            ),
            Lasting(
                who: .agent(rootRunning: .known(false)),
                words: "Allowed for what its session left running, for at most 24 hours.",
                forHost: "Allows api.code.example for what its session left running, for at most 24 hours.",
                detail: nil
            ),
        ]
    }

    /// The sentence above the answers names a whole service, and the grant is for one host of it, so there the host is
    /// named.
    @Test func `the words of Allow for this session say how long it lasts, and for which host`() throws {
        for row in try Self.lasting() {
            let choice = try #require(HoldWords.text(row.who).choices.last)
            #expect(choice.choice == .allowForSession)
            #expect(choice.consequence.text == row.words)
            #expect(choice.detail?.text == row.detail)
            let service = try HoldWords.text(row.who, to: HeldPlaces.service)
            #expect(service.consequence(.allowForSession) == row.forHost)
        }
        #expect(Grant.longest == 24 * 60 * 60 * PolicyTime.microsecondsPerSecond)
    }

    /// Who tried what is told as it was when the hold began. What an answer does is told as it is now.
    @Test func `once the agent has exited the answers speak of what it left, and the rest stays`() throws {
        let left = "What its session left running keeps working."
        let lasting = "Allowed for what its session left running, for at most 24 hours."
        for root in [Observed<Bool>.known(true), .unknown(.notReported), .known(false)] {
            var words = try HoldWords(.agent(rootRunning: root))
            words.hold(HeldPlaces.drop)
            let before = try words.text()
            let after = try words.text(hasSinceExited: true)
            #expect(after.consequence(.keepStopped) == "Nothing leaves. \(left)")
            #expect(after.consequence(.allowForSession) == lasting)
            #expect(after.choices.last?.detail == nil)
            #expect(after.consequence(.allowOnce) == before.consequence(.allowOnce))
            #expect(after.who == before.who && after.sentence == before.sentence && after.pause == before.pause)
            #expect((after == before) == (root == .known(false)))
        }
        // Nothing of it is said of a program that has no session.
        var app = try HoldWords(.app())
        app.hold(HeldPlaces.drop)
        #expect(try app.text(hasSinceExited: true) == app.text())
    }
}
