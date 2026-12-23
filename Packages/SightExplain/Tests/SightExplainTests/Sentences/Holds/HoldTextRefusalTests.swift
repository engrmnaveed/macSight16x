// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The parts no words are made from: those of two holds, and those of a hold nobody is asked about.
struct HoldTextRefusalTests {
    static func agentFacts() throws -> HoldPromptFacts {
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.drop)
        return try words.facts()
    }

    static func make(
        _ facts: HoldPromptFacts,
        subject: Subject? = nil,
        project: Observed<ObservedString>?,
        decision: DecisionFacts? = nil
    ) throws {
        _ = try HoldPromptFacts(
            prompt: facts.prompt,
            subject: subject ?? facts.subject,
            tool: facts.tool,
            project: project,
            decision: decision ?? facts.decision
        )
    }

    @Test func `the subject must be able to be who the prompt is about`() throws {
        let facts = try Self.agentFacts()
        #expect(throws: Never.self) { try Self.make(facts, project: facts.project) }
        #expect(throws: HoldTextRefusal.subjectOfAnotherHold) {
            try Self.make(facts, subject: Subjects.observed("Zoom"), project: nil)
        }
        #expect(throws: HoldTextRefusal.subjectOfAnotherHold) {
            try Self.make(facts, subject: Subjects.registered("Codex"), project: facts.project)
        }
        // A session's project is known or it is not; it is never that there is none.
        #expect(throws: HoldTextRefusal.subjectOfAnotherHold) { try Self.make(facts, project: nil) }

        var app = try HoldWords(.app())
        app.hold(HeldPlaces.drop, reason: .rule)
        let appFacts = try app.facts()
        #expect(throws: HoldTextRefusal.subjectOfAnotherHold) {
            try Self.make(appFacts, subject: facts.subject, project: facts.project)
        }
        #expect(throws: HoldTextRefusal.subjectOfAnotherHold) { try Self.make(appFacts, project: facts.project) }
    }

    @Test func `the decision must be a hold's, for the reason the first flow was held for`() throws {
        let facts = try Self.agentFacts()
        #expect(throws: Never.self) {
            try Self.make(facts, project: facts.project, decision: HoldWords.decision(nil))
        }
        #expect(throws: HoldTextRefusal.decisionOfAnotherHold) {
            try Self.make(facts, project: facts.project, decision: HoldWords.decision(.alwaysAsk))
        }
        #expect(throws: HoldTextRefusal.decisionOfAnotherHold) {
            try Self.make(facts, project: facts.project, decision: HoldWords.decision(.scored, verdict: .note))
        }
    }

    /// Nobody is asked about another person's connection (decision #62 a): there is no prompt to make words of, and a
    /// subject of another account is refused beside any prompt.
    @Test func `another account's flow has no words`() throws {
        let who = try HeldActor.app()
        var queue = HoldQueue(settings: .standard, sight: .inSight)
        let flow = HeldFlow(
            flow: ConnectionID(rawValue: UUID()),
            key: FlowKey(
                actor: who.actor, destination: HeldPlaces.drop, transport: .tcp, historyIsNotKept: false,
                isOtherAccount: true
            ),
            process: .unknown(.notReported),
            isOtherAccount: true,
            isBrowser: false,
            reason: .rule,
            rule: nil,
            amount: .atStart,
            paused: HoldWords.start
        )
        _ = queue.hold(flow, newHold: HoldID(rawValue: UUID()))
        #expect(queue.prompt == nil)

        let facts = try Self.agentFacts()
        let another = try Subject(
            id: ActorID(), session: facts.subject.session, kind: .agent, name: facts.subject.name,
            basis: facts.subject.basis, account: .another
        )
        #expect(throws: HoldTextRefusal.anotherAccount) {
            try Self.make(facts, subject: another, project: facts.project)
        }
    }

    /// A compiler made from a knowledge base the words do not have would add a service they could not name.
    @Test func `a service the knowledge base given does not list is refused, not named by its key`() throws {
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.service)
        let file = KnowledgeFixture.file.replacingOccurrences(of: "example-code-host", with: "example-file-host")
        let other = try DestinationKnowledgeBase(decoding: Array(file.utf8), suffixes: Suffixes.bundled)
        let facts = try words.facts()
        #expect(throws: HoldTextRefusal.serviceNotListed) {
            try HoldText(
                facts, compiler: HoldWords.compiler(), knowledgeBase: other, context: CopyGuideTimelineTests.context
            )
        }
    }
}
