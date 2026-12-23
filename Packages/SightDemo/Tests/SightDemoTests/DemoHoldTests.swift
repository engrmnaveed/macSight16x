// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import SightPolicy
import Testing

/// The sample day's one hold (`DemoReview.holds(through:)`), as a real hold queue gives it, against the copy guide's
/// "The hold, in full" (§8) and "The hold choices" (§5), the timeline and the stated decision.
struct DemoHoldTests {
    /// Six seconds into the hold, when the guide's screens about it are set.
    static let asked = Day.at(9, 40, 13)

    static func prompt(_ review: DemoReview? = nil, at moment: Date = asked) throws -> HoldPrompt {
        try #require((review ?? SampleDayReview.make()).holds(through: moment).prompt)
    }

    /// The words on a choice's control.
    static func label(_ choice: HoldChoice) -> String {
        switch choice {
        case .keepStopped: "Keep stopped"
        case .allowOnce: "Allow once"
        case .allowForSession: "Allow for this session"
        case .addToScope: "Add to scope"
        }
    }

    // MARK: - The prompt, against the guide

    /// "Claude Code · acme-api · through `curl`", each read from what the prompt itself holds.
    @Test func `who the prompt names is the guide's`() throws {
        let first = try Self.prompt().first
        guard case let .session(session) = first.key.actor else {
            Issue.record("the hold is not a session's")
            return
        }
        let actor = try #require(Day.scenario.actor(of: session.root.process))
        #expect(actor.processes.first == session.root.process)
        let entry = try #require(Bundled.registry?.entries.first { $0.key == session.root.agent })
        let process = try #require(Day.scenario.processes.first { $0.key == first.process.knownValue })
        let scope = try #require(SampleDayPolicy.make().scope(of: actor.id))
        #expect(session.project.knownValue == scope.project)
        #expect(session.kind == .agent)
        #expect(session.chain == .none)
        let words = try [
            entry.name.untrusted,
            #require(actor.project).untrusted,
            "through `\(#require(process.name.knownValue).untrusted)`",
        ]
        #expect(try CopyGuide.line(after: "- Who:") == words.joined(separator: " · "))
    }

    /// Where it goes and how much it tried to send: "tried to send 1.2 MB", and none of it had left.
    @Test func `where it goes and what it tried to send are the guide's`() throws {
        let review = try SampleDayReview.make()
        let prompt = try Self.prompt(review)
        let host = try #require(HostName(ObservedString(SampleDayReview.held)))
        #expect(prompt.reach(of: .keepStopped, with: review.compiler) == .host(host, address: nil))
        #expect(try CopyGuide.line(after: "- Where:").hasPrefix("`\(host.untrusted)` — \"Not recognized."))

        let attempted = try #require(prompt.amounts.largestAttempted)
        let sentence = try CopyGuide.line(after: "- Sentence:")
        #expect(sentence.contains("tried to send \(Day.formatter.byteSize(Int64(attempted))) to"))
        #expect(prompt.amounts.mostAlreadySent == 0)
        #expect(prompt.amounts.isBeforeAnyData)
        #expect(!prompt.amounts.hasNotKnown)
        #expect(prompt.flowsWaiting == 1)
        #expect(prompt.alsoWaiting.isEmpty)
        #expect(prompt.ports == [443])
    }

    /// The signals beside the prompt are the decision's, while it waits.
    @Test func `why it was held is the guide's three signals`() throws {
        let prompt = try Self.prompt()
        let decision = try #require(SampleDayPolicy.make().decision(of: prompt.first.flow, through: Self.asked))
        let detail = DecisionDetail(decision, context: Activity.context)
        #expect(try detail.signals.map(\.sentence.text) == DemoPolicyDecisionTests.guideSignals().map(\.words))
        #expect(detail.verdict.text == "Held, waiting for you")
        #expect(prompt.first.reason == decision.reason)
    }

    /// "Stops by itself in 0:24": the countdown comes from the queue's deadline, and stopping is what nobody's answer
    /// becomes for an agent.
    @Test func `it stops by itself in 24 seconds`() throws {
        let prompt = try Self.prompt()
        let left = prompt.deadline - DemoReview.moment(Self.asked).steady
        #expect(prompt.onTimeout == .stop)
        let words = "Stops by itself in \(Day.formatter.countdown(.microseconds(left)))"
        #expect(try CopyGuide.line(after: "- Countdown:") == "\"\(words)\"")
    }

    @Test func `with no answer it does stop by itself, 30 seconds after it was held`() throws {
        var holds = try SampleDayReview.make().holds(through: Self.asked)
        #expect(holds.advance(to: DemoReview.moment(Day.at(9, 40, 36))).isEmpty)
        let ends = holds.advance(to: DemoReview.moment(Day.at(9, 40, 37)))
        #expect(ends.map(\.ending) == [.timedOut(.stop)])
        #expect(ends.map(\.flowsShown) == [1])
        #expect(ends.map(\.flowsNotShown) == [0])
        #expect(holds.prompt == nil)
    }

    // MARK: - The choices

    @Test func `the choices are the guide's three, in its order, and Add to scope`() throws {
        let choices = try Self.prompt().choices.map(Self.label)
        let guide = try CopyGuide.table(after: "**The hold choices**").compactMap(\.first)
        #expect(guide.count == 3)
        #expect(choices == guide + ["Add to scope"])
        #expect(try CopyGuide.line(after: "**Buttons:**").contains("Add to scope"))
    }

    /// The same upload again, a second after the answer.
    static func again(_ prompt: HoldPrompt) -> HeldFlow {
        let first = prompt.first
        return HeldFlow(
            flow: ConnectionID(rawValue: UUID()), key: first.key, process: first.process,
            isOtherAccount: first.isOtherAccount, isBrowser: first.isBrowser, reason: first.reason, rule: first.rule,
            amount: first.amount, paused: DemoReview.moment(asked.addingTimeInterval(1))
        )
    }

    static func answer(_ answer: HoldResolution.Answer, _ holds: inout HoldQueue) throws -> [HoldEnding] {
        let resolution = try HoldResolution(#require(holds.prompt), answer: answer)
        let reply = holds.resolve(resolution, at: DemoReview.moment(asked), newHold: HoldID(rawValue: UUID()))
        #expect(reply.result == .taken)
        #expect(reply.left.isEmpty)
        return reply.ends.map(\.ending)
    }

    /// "Nothing leaves. Claude Code keeps working." The answer ends no session, and a retry is stopped with no prompt.
    @Test func `after Keep stopped nothing leaves, a retry included`() throws {
        var holds = try SampleDayReview.make().holds(through: Self.asked)
        let prompt = try #require(holds.prompt)
        #expect(try Self.answer(.keepStopped, &holds) == [.keptStopped])
        guard case let .keptStopped(stop) = holds.hold(Self.again(prompt), newHold: HoldID(rawValue: UUID())).outcome
        else {
            Issue.record("a retry was not stopped")
            return
        }
        #expect(stop.hold == prompt.hold)
    }

    /// "This upload goes through. The next one is held again."
    @Test func `after Allow once this upload goes through and the next one is held`() throws {
        var holds = try SampleDayReview.make().holds(through: Self.asked)
        let prompt = try #require(holds.prompt)
        #expect(try Self.answer(.allowOnce(prompt.flows), &holds) == [.allowedOnce])
        guard case .waits = holds.hold(Self.again(prompt), newHold: HoldID(rawValue: UUID())).outcome else {
            Issue.record("the next upload was not held")
            return
        }
    }

    /// The change to the sample policy that a lasting choice makes, admitted and compiled as the app does before it
    /// answers.
    static func change(_ choice: HoldChoice, _ review: DemoReview) throws -> (change: PolicyChange, policy: Policy) {
        let demo = try SampleDayPolicy.make()
        let change = try #require(prompt(review).change(
            for: choice,
            at: DemoReview.moment(asked).wall,
            with: review.compiler,
            startingFrom: .codingAgent,
            newID: { UUID() }
        ))
        let changed = try review.compiler.admit(
            demo.admitted.policy.applying(change), changedFrom: demo.admitted
        )
        _ = try review.compiler.compile(changed, generation: 2, sessions: review.sessions(at: asked))
        return (change, changed.policy)
    }

    /// "Allowed until Claude Code stops working in acme-api.": one grant, for this session and this host.
    @Test func `with Allow for this session this session gets a grant for the host`() throws {
        let review = try SampleDayReview.make()
        let (change, policy) = try Self.change(.allowForSession, review)
        guard case let .grant(grant) = change, case let .session(root) = grant.subject.kind else {
            Issue.record("the choice gives no grant for a session")
            return
        }
        #expect(policy.grants == [grant])
        #expect(try grant.destination == .host(DomainName(SampleDayReview.held)))
        let running = review.sessions(at: Self.asked)
        #expect(running.contains { $0.root == root && $0.root.agent.rawValue == "claude-code" })
        var holds = review.holds(through: Self.asked)
        #expect(try Self.answer(.allowForSession(grant), &holds) == [.allowedForSession(grant.id)])
    }

    /// The host joins the list of Claude Code's own scope for its project, and no scope is made for it.
    @Test func `with Add to scope the host joins Claude Code's scope`() throws {
        let review = try SampleDayReview.make()
        let (_, policy) = try Self.change(.addToScope, review)
        let before = try SampleDayPolicy.make().admitted.policy
        #expect(policy.scopes.count == before.scopes.count)
        let entry = try ScopeEntry(.host(DomainName(SampleDayReview.held)))
        #expect(try SampleDayReview.scope(of: "Claude Code", in: policy).mayReach
            == SampleDayReview.scope(of: "Claude Code", in: before).mayReach + [entry])
        var holds = review.holds(through: Self.asked)
        #expect(try Self.answer(.addToScope, &holds) == [.addedToScope])
    }

    // MARK: - The day

    @Test func `nothing waits before the hold begins or once it was answered`() throws {
        let review = try SampleDayReview.make()
        for (moment, count) in [
            (Day.scenario.dayStart, 0), (Day.at(9, 40, 6), 0), (Day.at(9, 40, 7), 1), (Day.at(9, 40, 30), 1),
            (Day.at(9, 40, 31), 0), (Day.now, 0),
        ] {
            #expect(review.holds(through: moment).count == count, "\(Day.formatter.clockTimeWithSeconds(moment))")
        }
    }

    /// The timeline states the hold and its answer as data; the queue works them out. They are one hold.
    @Test func `the queue, the timeline and the stated decision tell of one hold`() throws {
        let review = try SampleDayReview.make()
        let demo = try SampleDayPolicy.make()
        let prompt = try Self.prompt(review)
        for (moment, outcome) in [(Self.asked, HoldFacts.Outcome.waiting), (Day.now, .keptStoppedByYou)] {
            let record = try #require(Activity.records(Activity.make().inputs(through: moment)).last { $0.hold != nil })
            let hold = try #require(record.hold)
            #expect(record.id == prompt.first.flow)
            #expect(hold.id == prompt.hold)
            #expect(hold.outcome == outcome)
            #expect(hold.attempted.knownValue == prompt.amounts.largestAttempted)
            #expect(demo.decision(of: record.id, through: moment)?.hold?.outcome == outcome)
        }
        #expect(DemoReview.moment(Day.at(9, 40, 7)) == prompt.first.paused)
    }

    /// The person's answer lasts: at 10:02 the same upload is stopped at once, and counted on what the answer left.
    @Test func `at 10:02 a retry of the held upload is stopped and counted`() throws {
        let review = try SampleDayReview.make()
        var holds = review.holds(through: Day.now)
        var queue = review.queue(through: Day.now)
        let prompt = try Self.prompt(review)
        let first = prompt.first
        let retry = HeldFlow(
            flow: ConnectionID(rawValue: UUID()), key: first.key, process: first.process, isOtherAccount: false,
            isBrowser: false, reason: first.reason, rule: nil, amount: .atStart, paused: DemoReview.moment(Day.now)
        )
        guard case let .keptStopped(stop) = holds.hold(retry, newHold: HoldID(rawValue: UUID())).outcome else {
            Issue.record("the retry was not stopped")
            return
        }
        queue.count(stop)
        #expect(queue.items.map(\.flows) == [1, 1, 2])
    }
}
