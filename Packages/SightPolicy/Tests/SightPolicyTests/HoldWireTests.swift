// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The app follows the filter over messages that take time. In that time it may look at its queue by itself, or say
/// that its prompt can be seen, before it hears what the filter did first (policy-engine §6).
@Suite("Hold queue: messages on their way")
struct HoldWireTests {
    /// How the app comes to look at its queue at 0:00, while an Allow once is on its way.
    enum Look: CaseIterable, Sendable {
        case byItself, bySayingItIsInSight
    }

    /// The hold that is asked about next is one the app has not heard of yet: the flow that joined unseen, left waiting
    /// by the answer. The app has by then put the hold behind it on the prompt, by its own look.
    @Test(arguments: Look.allCases)
    func `an answer on its way at the deadline leaves the app and the filter with one prompt`(_ look: Look) throws {
        var filter = HoldBench()
        var app = HoldQueue(settings: .standard, sight: .inSight)
        // An app's flows, held by the person's own rule: unanswered they pass if they were asked about, else stop.
        // The first is drawn. The second joins it five seconds later, and a second after that one goes elsewhere.
        for (host, seconds) in [("drop.example", 5), ("drop.example", 1), ("other.example", 0)] as [(String, Int64)] {
            let flow = filter.flow(Holder.signedApp, to: Fixture.named(host), reason: .rule)
            try app.follow(#require(filter.hold(flow).request))
            filter.clock.advance(seconds: seconds)
        }
        let answered = try #require(app.prompt?.hold)
        let drawn = try #require(app.prompt?.flows.first)
        filter.clock.advance(microseconds: 23_990_000)
        let reply = filter.answer(answered, .allowOnce([drawn]))
        let left = try #require(reply.left.first?.hold)
        filter.clock.advance(microseconds: 10000)
        let guessed = switch look {
        case .byItself: app.advance(to: filter.clock.now)
        case .bySayingItIsInSight: app.setSight(.inSight, at: filter.clock.now)
        }
        #expect(guessed.map(\.hold) == [answered])
        app.follow(reply)
        #expect(filter.queue.prompt?.hold == left)
        #expect(app == filter.queue)
        // So the filter's word that the person was asked is true of what the prompt named.
        filter.clock.advance(microseconds: 29_990_000)
        #expect(app.prompt?.hold == left)
        #expect(filter.look().map(\.wasShown) == [true])
    }

    @Test(arguments: [5000, 30000] as [Int64])
    func `an app that looks by itself shows what the filter asks about`(_ delay: Int64) {
        var compared = 0
        var crossed = 0
        var asked = 0
        for seed in FuzzRun(defaultCount: 150).seeds {
            var random = TableRandom(seed: seed)
            var wires = Wires(delay: delay)
            for _ in 0 ..< 250 {
                wires.act(&random)
                wires.pass(microseconds: Int64(random.below(4_000_000)))
                for problem in wires.problems {
                    Issue.record("seed \(seed): \(problem)")
                }
                guard wires.problems.isEmpty else { return }
                compared += wires.isQuiet ? 1 : 0
                if let difference = wires.difference() {
                    Issue.record("seed \(seed): \(difference)")
                    return
                }
            }
            crossed += wires.crossed
            asked += wires.asked
        }
        #expect(compared > 1000, "\(compared) prompts compared")
        #expect(crossed > 20, "\(crossed) answers that left flows waiting came after the app had looked")
        #expect(asked > 100, "\(asked) holds asked about to the end")
    }
}

/// The two queues with the messages between them, and a record of what the app's prompt named and for how long.
private struct Wires {
    enum Word {
        case ends([HoldEnd]), request(HoldRequest), closed(ConnectionID), reply(HoldReply)
        case answer(HoldID, HoldResolution.Answer), sight(PromptSight, HoldMoment)
    }

    let delay: Int64
    private var filter = HoldBench()
    private var app = HoldQueue(settings: .standard, sight: .inSight)
    private var toApp: [(due: Int64, word: Word)] = []
    private var toFilter: [(due: Int64, word: Word)] = []
    private var open: [ConnectionID] = []

    /// The hold the app's prompt names in sight and since when, and the longest each hold was named without a break.
    private var named: (hold: HoldID, since: Int64)?
    private var longest: [HoldID: Int64] = [:]
    /// The holds the app ended by its own look.
    private var guessed: Set<HoldID> = []

    private(set) var problems: [String] = []
    private(set) var crossed = 0
    private(set) var asked = 0

    init(delay: Int64) {
        self.delay = delay
    }

    private var now: Int64 {
        filter.clock.now.steady
    }

    // MARK: What happens

    mutating func act(_ random: inout TableRandom) {
        switch random.below(8) {
        case 0 ..< 4:
            let isApps = random.chance(3)
            let flow = isApps
                ? filter.flow(Holder.signedApp, reason: random.pick([.rule, .onNewFloor]))
                : HoldStream.crowded(&random, &filter)
            let admission = filter.hold(flow)
            send(.ends(admission.ends))
            if let request = admission.request {
                send(.request(request))
                open.append(flow.flow)
            }
        case 4:
            guard !open.isEmpty else { return }
            let flow = open.remove(at: random.below(open.count))
            send(.ends(filter.queue.flowClosed(flow, at: filter.clock.now)))
            send(.closed(flow))
        case 5:
            let sight = random.pick([PromptSight.inSight, .inSight, .inSight, .outOfSight])
            note(app.setSight(sight, at: filter.clock.now))
            toFilter.append((now + delay, .sight(sight, filter.clock.now)))
        default:
            answer(&random)
        }
        watch()
    }

    /// The person answers what the app shows: now, or so late that the answer reaches the filter just before 0:00 and
    /// the reply comes just after. They had read all of the flows, or as many as were there a while ago.
    private mutating func answer(_ random: inout TableRandom) {
        if !random.chance(3), let deadline = app.prompt?.deadline {
            pass(microseconds: max(0, deadline - now - delay - Int64(random.below(Int(delay)))))
        }
        guard let prompt = app.prompt else { return }
        toFilter.append((now + delay, .answer(prompt.hold, HoldStream.answer(prompt, &random))))
    }

    /// When the next hold ends or the next message is due.
    private var next: Int64? {
        [filter.queue.nextDeadline, app.nextDeadline, toApp.first?.due, toFilter.first?.due].compactMap(\.self).min()
    }

    /// Lets time go by. Each queue ends its holds at its own deadlines, and each message is taken in when it is due.
    mutating func pass(microseconds: Int64) {
        let until = now + microseconds
        while let next, next <= until {
            filter.clock.advance(microseconds: max(0, next - now))
            take()
            watch()
        }
        filter.clock.advance(microseconds: until - now)
    }

    /// Takes in what is due now, the filter's own look first and the messages last.
    private mutating func take() {
        if let deadline = filter.queue.nextDeadline, deadline <= now {
            send(.ends(filter.look()))
        } else if let deadline = app.nextDeadline, deadline <= now {
            note(app.advance(to: filter.clock.now))
        } else if let first = toFilter.first, first.due <= now {
            toFilter.removeFirst()
            hear(first.word)
        } else if let first = toApp.first, first.due <= now {
            toApp.removeFirst()
            follow(first.word)
        }
    }

    private mutating func hear(_ word: Word) {
        switch word {
        case let .answer(hold, answer):
            let reply = filter.answer(hold, answer)
            check(reply.ends)
            if case let .allowOnce(flows) = answer {
                let passed = reply.ends.filter { $0.ending == .allowedOnce }.flatMap(\.flows)
                if !Set(passed).isSubset(of: flows) {
                    problems.append("an Allow once passed a flow it did not name")
                }
            }
            toApp.append((now + delay, .reply(reply)))
        case let .sight(sight, moment):
            send(.ends(filter.queue.setSight(sight, at: moment)))
        case .ends, .request, .closed, .reply:
            break
        }
    }

    private mutating func follow(_ word: Word) {
        switch word {
        case let .ends(ends): app.follow(ends)
        case let .request(request): app.follow(request)
        case let .closed(flow): app.follow(closed: flow)
        case let .reply(reply):
            if !reply.left.isEmpty, let answered = reply.ends.last?.hold, guessed.contains(answered) {
                crossed += 1
            }
            app.follow(reply)
        case .answer, .sight: break
        }
    }

    private mutating func send(_ word: Word) {
        if case let .ends(ends) = word {
            check(ends)
            guard !ends.isEmpty else { return }
        }
        toApp.append((now + delay, word))
    }

    // MARK: What is checked

    private mutating func note(_ ends: [HoldEnd]) {
        guessed.formUnion(ends.map(\.hold))
    }

    /// Notes what the app's prompt names in sight now.
    private mutating func watch() {
        let hold = app.sight == .inSight ? app.prompt?.hold : nil
        guard hold != named?.hold else { return }
        if let named {
            longest[named.hold] = max(longest[named.hold] ?? 0, now - named.since)
        }
        named = hold.map { ($0, now) }
    }

    /// A hold that timed out as one the person was asked about was named by the app's prompt all that time, but for the
    /// time the messages take.
    private mutating func check(_ ends: [HoldEnd]) {
        for end in ends where end.wasShown {
            guard case .timedOut = end.ending else { continue }
            asked += 1
            let since = named?.hold == end.hold ? named?.since : nil
            let shown = max(longest[end.hold] ?? 0, since.map { end.ended.steady - $0 } ?? 0)
            if shown < 30_000_000 - 2 * delay {
                problems.append("a hold counted as asked about was on the app's prompt for \(shown) microseconds")
            }
        }
    }

    /// Whether every message was heard, and no hold is about to end.
    var isQuiet: Bool {
        let next = [filter.queue.nextDeadline, app.nextDeadline].compactMap(\.self).min()
        return toApp.isEmpty && toFilter.isEmpty && next.map { $0 > now + 2 * delay } ?? true
    }

    /// What is different between the two once every message was heard. Their countdowns may differ by the time the
    /// messages take.
    func difference() -> String? {
        guard isQuiet else { return nil }
        guard let shown = app.prompt, let named = filter.queue.prompt else {
            return app.prompt == nil && filter.queue.prompt == nil ? nil : "one has a prompt and the other has none"
        }
        guard shown.hold == named.hold, shown.flows == named.flows, shown.alsoWaiting == named.alsoWaiting,
              app.count == filter.queue.count
        else { return "the prompts are of different holds" }
        return abs(shown.deadline - named.deadline) <= 2 * delay ? nil : "the countdowns are apart"
    }
}
