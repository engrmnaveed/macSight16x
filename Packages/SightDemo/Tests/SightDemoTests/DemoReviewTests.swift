// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The sample day's review queue (`DemoReview.queue(through:)`), as a real queue gives it: the three things that wait
/// at 10:02, on two cards, against the frame that draws them (B14) and the copy guide's status words (§5).
struct DemoReviewTests {
    /// The queue's cards at a moment, under the sample policy.
    static func cards(at moment: Date = Day.now, _ activity: DemoActivity? = nil) throws -> [ReviewCard] {
        let review = try SampleDayReview.make(activity)
        return try review.queue(through: moment)
            .cards(in: SampleDayPolicy.make(activity).admitted.policy, review.context(at: moment))
    }

    /// The words B14 draws, tags left out.
    static func frame() throws -> String {
        let text = String(bytes: Bundled.bytes("docs/design/handoff/B14-Scopes-and-review.dc.html"), encoding: .utf8)
        return try #require(text).replacing(/<[^>]+>/, with: "")
    }

    // MARK: - Three things on two cards

    /// Claude Code's two new places on one card and Codex's stop on another, the newest first.
    @Test func `three things wait at 10:02, on two cards`() throws {
        let review = try SampleDayReview.make()
        #expect(review.queue(through: Day.now).items.count == 3)
        #expect(try Self.frame().contains("3 things to review when you have a minute."))

        let cards = try Self.cards()
        #expect(cards.map(\.actor?.agent?.rawValue) == ["claude-code", "codex"])
        #expect(cards.map(\.lines.count) == [2, 1])
        #expect(cards.flatMap(\.lines).map(\.flows) == [1, 1, 1])
        let host = try #require(HostName(ObservedString(SampleDayReview.held)))
        #expect(try cards.flatMap(\.lines).map(\.destination) == [
            .host(host, address: nil),
            .service(ServiceKey("toolchain-telemetry")),
            .address(SampleDayReview.stopped),
        ])
        let frame = try Self.frame()
        #expect(frame.contains("Claude Code reached 2 new services"))
        #expect(frame.contains("Codex was stopped once"))
        #expect(frame.contains("203.0.113.42"))
    }

    /// Each card is about the project its agent works in, whose scope an action changes.
    @Test func `each line is about its agent's own project`() throws {
        let policy = try SampleDayPolicy.make().admitted.policy
        let cards = try Self.cards()
        for (card, name) in zip(cards, ["Claude Code", "Codex"]) {
            let scope = try SampleDayReview.scope(of: name, in: policy)
            #expect(scope.project != nil)
            #expect(card.lines.allSatisfy { $0.project == scope.project })
            #expect(card.actor == scope.owner)
        }
    }

    /// The word the guide's §5 has for what happened to an item.
    static func statusWord(_ cause: ReviewItem.Cause) -> String? {
        switch cause {
        case .noted: "New"
        case .held(.keptStopped): "Stopped by you"
        case .stopped: "Stopped"
        case .held: nil
        }
    }

    /// "New", noted 09:26. "Stopped" by you 09:40. "Stopped", 08:31. The words are the guide's, and the timeline's for
    /// the two that are in the day.
    @Test func `each says what happened to it and when, as the frame does`() throws {
        let items = try SampleDayReview.make().queue(through: Day.now).items
        #expect(items.map { Self.statusWord($0.cause) } == ["Stopped", "New", "Stopped by you"])
        #expect(items.map { Day.formatter.clockTime(Self.date($0.lastSeen)) } == ["08:31", "09:26", "09:40"])
        let guide = try CopyGuide.table(after: "**Status words**").compactMap(\.first)
        #expect(items.allSatisfy { Self.statusWord($0.cause).map(guide.contains) == true })
        let frame = try Self.frame()
        for words in ["noted 09:26", "by you 09:40", "08:31"] {
            #expect(frame.contains(words))
        }
        #expect(items.last?.cause == .held(.keptStopped))
        #expect(items.last?.flowsShown == items.last?.flows)
        #expect(items.allSatisfy { $0.flowsNotShown == 0 })

        let bursts = try BurstGrouper.group(Activity.make().inputs(through: Day.now))
        let rows = bursts.compactMap { ConnectionRow($0, session: nil, context: Activity.context)?.verdict.text }
        #expect(rows.count { $0 == "New" } == 1)
        #expect(rows.count { $0 == "Stopped by you" } == 1)
        #expect(rows.count { $0 == "Stopped" } == 0)
    }

    /// While the hold waits its row reads "Held", and nothing of it is in review yet.
    @Test func `a hold that waits is held, and not yet to review`() throws {
        let bursts = try BurstGrouper.group(Activity.make().inputs(through: DemoHoldTests.asked))
        let rows = bursts.compactMap { ConnectionRow($0, session: nil, context: Activity.context)?.verdict.text }
        #expect(rows.count { $0 == "Held" } == 1)
        #expect(try CopyGuide.table(after: "**Status words**").contains { $0.first == "Held" })
        #expect(try SampleDayReview.make().queue(through: DemoHoldTests.asked).items.count == 2)
    }

    @Test func `each thing waits from the moment it happened`() throws {
        let review = try SampleDayReview.make()
        for (moment, count) in [
            (Day.at(8, 31).addingTimeInterval(-86401), 0), (Day.scenario.dayStart, 1), (Day.at(9, 26, 1), 1),
            (Day.at(9, 26, 2), 2), (Day.at(9, 40, 30), 2), (Day.at(9, 40, 31), 3), (Day.now, 3),
        ] {
            #expect(review.queue(through: moment).items.count == count, "\(moment)")
        }
    }

    // MARK: - Codex's stop

    /// It was stopped the day before, in a session that has ended, so no record of the day has it.
    @Test func `the stop is of the day before, and in no record of the day`() throws {
        let review = try SampleDayReview.make()
        let item = try #require(review.queue(through: Day.now).items.first)
        #expect(Self.date(item.lastSeen) == Day.at(8, 31).addingTimeInterval(-86400))
        guard case let .session(session) = item.record.actor else {
            Issue.record("the stop is not a session's")
            return
        }
        #expect(session.root.process.startDate < Self.date(item.firstSeen))
        #expect(Day.scenario.actor(of: session.root.process) == nil)
        #expect(!review.sessions(at: Day.now).contains { $0.root == session.root })
        #expect(review.sessions(at: Day.now).contains { $0.root.agent == session.root.agent })

        let address = SampleDayReview.stopped
        let records = try Activity.everyRecord(Activity.make().inputs(through: Day.now))
        #expect(records.allSatisfy { $0.remote.knownValue?.address != address })
        #expect(try SampleDayPolicy.make().history(before: Day.now).onThisMac.contains(.address(address)) == false)
    }

    /// Its scope stops something new, and none of its lists has the address.
    @Test func `what stopped it is Codex's scope`() throws {
        let policy = try SampleDayPolicy.make().admitted.policy
        let scope = try SampleDayReview.scope(of: "Codex", in: policy)
        let item = try #require(SampleDayReview.make().queue(through: Day.now).items.first)
        #expect(item.cause == .stopped)
        #expect(item.record.reason == .onNewFloor)
        #expect(scope.onNew == .stop)
        guard case let .kept(destination, rule) = item.record.place else {
            Issue.record("where it went is not kept")
            return
        }
        #expect(rule == nil)
        let expansion = try DemoExpansion(knowledgeBase: Activity.make().knowledgeBase)
        for list in ScopeList.allCases {
            #expect(scope.use(list, for: destination, expansion: expansion) == nil)
        }
    }

    /// It waits the seven days any item does: until 08:31 on 8 December.
    @Test func `the stop leaves the queue undecided after seven days`() throws {
        var queue = try SampleDayReview.make().queue(through: Day.now)
        let last = Day.at(8, 31).addingTimeInterval(6 * 86400)
        #expect(queue.expire(at: DemoReview.moment(last.addingTimeInterval(-1)).wall).isEmpty)
        #expect(queue.expire(at: DemoReview.moment(last).wall).map(\.outcome) == [.undecided])
        #expect(queue.items.count == 2)
    }

    // MARK: - What each offers

    /// B14 offers Claude Code's card "Add both to scope", "Allow for this session" and "Stop these", and Codex's no
    /// session, since yesterday's has ended. The hour is `../decisions.md` #51 d's.
    @Test func `each line offers every action that would do what it says`() throws {
        let cards = try Self.cards()
        #expect(cards.map(\.offers) == [
            [.addToScope, .allowForSession, .allowForOneHour, .stop],
            [.addToScope, .allowForOneHour, .stop],
        ])
        for line in cards.flatMap(\.lines) {
            #expect(line.offers.contains(.addToScope))
            #expect(line.pauses.isEmpty)
            #expect(line.endedByStop.isEmpty)
            #expect(ReviewAction.allCases.allSatisfy { line.overruler(of: $0) == nil })
        }
    }

    // MARK: - The sessions and what they are read with

    /// The sessions that run are the ones the Agents list has at the same moment, each judged by its own scope.
    @Test func `the sessions are the Agents list's`() throws {
        let review = try SampleDayReview.make()
        let demo = try SampleDayPolicy.make()
        let agents = try DemoAgentsTests.agents()
        for moment in [Day.scenario.dayStart, Day.at(8, 5), Day.at(8, 47), Day.at(9, 12), Day.now] {
            let sessions = review.sessions(at: moment)
            let listed = agents.reading(at: moment).sessions.map(\.subject)
            #expect(sessions.count == listed.count)
            for (session, subject) in zip(sessions, listed) {
                let scope = try #require(subject.session.flatMap { demo.scope(of: $0) })
                #expect(scope.owner.agent == session.root.agent)
                #expect(session.project.knownValue == scope.project)
                #expect(session.kind == (subject.kind == .bot ? .bot : .agent))
                #expect(session.root.rule == (subject.basis.rule ?? .executablePath))
                #expect(session.chain == .none)
            }
        }
        #expect(review.sessions(at: Day.now).count == 4)
    }

    /// With the suffix list not read, a service has no name, as everywhere in the demo. The same three things wait, and
    /// the telemetry reads as its host.
    @Test func `the queue is the same with a suffix list that was not read, but for the service's name`() throws {
        let activity = try Activity.make(suffixes: .notRead)
        let items = try SampleDayReview.make(activity).queue(through: Day.now).items
        #expect(try items.map(\.id) == SampleDayReview.make().queue(through: Day.now).items.map(\.id))
        let host = try #require(HostName(ObservedString(SampleDayReview.telemetry)))
        #expect(try Self.cards(activity).first?.lines.last?.destination == .host(host, address: nil))
    }

    @Test func `the hold and the queue are the same every time they are made`() throws {
        let first = try SampleDayReview.make()
        let second = try SampleDayReview.make()
        for moment in [Day.scenario.dayStart, DemoHoldTests.asked, Day.now] {
            #expect(first.holds(through: moment) == second.holds(through: moment))
            #expect(first.queue(through: moment) == second.queue(through: moment))
        }
    }

    /// Demo mode works out no digest, since it imports no system module that makes one: the tables state it.
    @Test func `the stated digest is the demo knowledge base's`() {
        #expect(SampleDay.knowledgeBaseDigest == Array(SHA256.hash(data: SampleDay.knowledgeBaseFile).prefix(8)))
    }

    /// A date too far out for the policy's clock is its last or its first moment, never a crash.
    @Test func `any date is a moment`() {
        #expect(DemoReview.moment(Date(timeIntervalSince1970: 1.5)).wall.microseconds == 1_500_000)
        #expect(DemoReview.moment(Date(timeIntervalSince1970: .infinity)).steady == .max)
        #expect(DemoReview.moment(Date(timeIntervalSince1970: -.infinity)).steady == .min)
        #expect(DemoReview.moment(Date(timeIntervalSince1970: .nan)).steady == .min)
    }

    static func date(_ time: PolicyTime) -> Date {
        Date(timeIntervalSince1970: Double(time.microseconds) / 1_000_000)
    }
}
