// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The words the list needs once it is fed: an app's line, a browser's, another account's, the rows not shown and the
/// notices under the rows.
struct AgentsListSentenceTests {
    static let context = AgentsWords.context

    static func actor(_ subject: Subject, _ destination: Destination, times: Int = 1, sent: UInt64) throws
        -> ActorToday
    {
        let inputs = try (0 ..< times).map { index in
            try BurstGrouper.Input.connection(Flow.record(
                subject: subject,
                destination: destination,
                bytes: .known(ByteCounts(sent: index == 0 ? sent : 0, received: 0)),
                firstSeen: Double(index),
                end: Double(index)
            ))
        }
        return try #require(ActorsToday(inputs).actor(subject))
    }

    @Test func `an app's line is its services and what it sent, with no count of new ones`() throws {
        let app = try Subjects.observed("Slack")
        let actor = try Self.actor(app, Places.service("svc-a"), times: 3, sent: 1_500_000)
        #expect(Sentence.appName(actor, context: Self.context).text == "Slack")
        #expect(Sentence.appDetail(actor, context: Self.context).text == "1 service · sent 1.5 MB")
    }

    /// The owner's ruling of 16 December 2026: a browser's line counts connections and names no place.
    @Test func `a browser's line is its connections, never a count of services`() throws {
        let browser = try Subjects.observed("Safari")
        let many = try Self.actor(browser, .notKept, times: 8, sent: 2_000_000)
        #expect(Sentence.appDetail(many, context: Self.context).text == "8 connections · sent 2.0 MB")
        let one = try Self.actor(browser, .notKept, sent: 2_000_000)
        #expect(Sentence.appDetail(one, context: Self.context).text == "1 connection · sent 2.0 MB")
        #expect(Sentence.browsersNotKept.text == "Sight doesn't keep where browsers connect.")
    }

    /// `../decisions.md` #62 a: shown clearly as another user's, with nothing judged of it.
    @Test func `another account's program is told as another account's, by its connections alone`() throws {
        let program = try Subjects.observed("sync-helper", kind: .program)
        let other = try Subject(
            id: program.id, session: nil, kind: .program, name: program.name, basis: program.basis, account: .another
        )
        let place = try Places.address(.ipv4(192, 0, 2, 17))
        let actor = try Self.actor(other, place, sent: 12000)
        #expect(Sentence.appName(actor, context: Self.context).text == "sync-helper")
        #expect(
            Sentence.appDetail(actor, context: Self.context).text
                == "Another account on this Mac · 1 connection · sent 12 KB"
        )
        let sampled = try SampleDay.record(
            other, place, bytes: .unknown(.notCovered), from: Clock.at(0), seen: Clock.at(1), sampled: true
        )
        let blind = try #require(ActorsToday([sampled]).actor(other))
        #expect(Sentence.appDetail(blind, context: Self.context).text == "Another account on this Mac")
    }

    @Test func `with no figure known exactly an app was online today, and nothing more is said`() throws {
        let app = try Subjects.observed("app-a")
        let sampled = try SampleDay.record(
            app, Places.service("svc-a"), bytes: .unknown(.notCovered), from: Clock.at(0), seen: Clock.at(1),
            sampled: true
        )
        let actor = try #require(ActorsToday([sampled]).actor(app))
        #expect(Sentence.appDetail(actor, context: Self.context) == Sentence.onlineToday)
        #expect(Sentence.onlineToday.text == "Online today")
    }

    /// A program can call itself anything: its name goes through the rules every actor's does.
    @Test(arguments: ["You", "Slack\u{202E}", "Another account on this Mac", "%@ %n", "Claude Code"])
    func `an app's name goes through the name rules, with one span`(_ name: String) throws {
        let actor = try Self.actor(Subjects.observed(name), Places.service("svc-a"), sent: 1)
        let sentence = Sentence.appName(actor, context: Self.context)
        #expect(sentence == Sentence(body: actor.subject.actorPhrase(atStart: true, tool: nil, context: Self.context)))
        #expect(sentence.reading(.styled).names.count == 1)
        #expect(sentence.text != name)
        #expect(Sentence.appDetail(actor, context: Self.context).reading(.styled).names.isEmpty)
    }

    @Test func `what a row sent stands alone in the long form, and is left out when not known`() throws {
        #expect(
            try Sentence.sentToday(Agents.totals(14, new: 2, sent: 3_400_000), context: Self.context)?.text
                == "sent 3.4 MB"
        )
        let notKnown = try ServiceTotals(
            services: Agents.exact(1), newServices: Agents.exact(0), sent: Agents.notKnown(UInt64.self)
        )
        #expect(Sentence.sentToday(notKnown, context: Self.context) == nil)
    }

    /// A person must not read "more rows" as all calm when one of them may be an agent or can be reached.
    @Test func `the rows not shown are counted, and say what a person would want to know of them`() throws {
        func words(_ runs: [AgentRun], _ possible: Int = 0) throws -> String? {
            try Sentence.rowsNotShown(
                runs: runs,
                possibleAgents: (0 ..< possible).map { _ in try Agents.aider() },
                context: Self.context
            )?.text
        }
        func bot(_ exposure: Observed<AgentRun.Reach> = .known(.none)) throws -> AgentRun {
            try Agents.run(Subjects.bot("bot-a"), exposure: exposure)
        }
        #expect(try words([]) == nil)
        #expect(try words([bot()]) == "1 more row isn't shown.")
        #expect(try words([bot(), bot(.known(.thisMacOnly)), bot(.unknown(.notCovered))])
            == "3 more rows aren't shown.")
        #expect(try words([], 1) == "1 more row isn't shown. It's a possible agent.")
        #expect(try words([bot()], 2) == "3 more rows aren't shown. Some are possible agents.")
        #expect(try words([bot(.known(.anyDeviceOnYourNetwork))])
            == "1 more row isn't shown. It's reachable from your network.")
        #expect(try words([bot(.known(.notKnown))])
            == "1 more row isn't shown. It may be reachable from your network.")
        #expect(try words([bot(), bot(.known(.notKnown))])
            == "2 more rows aren't shown. Some may be reachable from your network.")
        #expect(try words([bot(.known(.notKnown)), bot(.known(.anyDeviceOnYourNetwork))], 1)
            == "3 more rows aren't shown. Some are possible agents. Some are reachable from your network.")
    }

    @Test func `possible agents alone have a status of their own, which calls none an agent`() {
        #expect(Sentence.possibleAgentsStatus(0, context: Self.context) == nil)
        #expect(Sentence.possibleAgentsStatus(1, context: Self.context)?.text == "1 program may be an agent.")
        #expect(Sentence.possibleAgentsStatus(2, context: Self.context)?.text == "2 programs may be agents.")
        #expect(Sentence.possibleAgentsTitle.text == "Possible agents")
    }

    @Test func `the notices under the rows are one line, each with its detail, in the order given`() {
        #expect(Sentence.agentsNotices([]) == nil)
        #expect(
            Sentence.agentsNotices([.registryRefused])?.text
                == "Sight couldn't read its list of agents, so it recognizes none."
        )
        #expect(
            Sentence.agentsNotices([.registryRefused, .possibleAgentsNeedNetworkVisibility])?.text
                == "Sight couldn't read its list of agents, so it recognizes none. Network visibility is off. "
                + "Sight finds possible agents by seeing which programs talk to model providers. "
                + "Turn on network visibility to see them."
        )
    }

    /// The long form of the list has no closing line, so the notice says it (ruling Q23).
    @Test func `with no bot recognized, the notices end with that`() {
        let none = "Sight's list of agents has no bots yet, so it recognizes none."
        #expect(Sentence.agentsNotices([], recognizesBots: false)?.text == none)
        #expect(Sentence.agentsNotices([.possibleAgentsNeedNetworkVisibility], recognizesBots: false)?.text
            .hasSuffix("Turn on network visibility to see them. " + none) == true)
    }

    @Test func `with none of the person's apps, the row's title counts none`() {
        #expect(Sentence.appsTitle(nil, context: Self.context).text == "Apps")
    }
}
