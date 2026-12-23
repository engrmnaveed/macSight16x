// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// An Allow once given just before 0:00 leaves a flow waiting, and the app looks at its queue by itself before it hears
/// of it. In every order of what may happen around that moment, the app comes to the filter's prompt (policy-engine
/// §6).
@Suite("Hold queue: every order around an answer at the deadline")
struct HoldWireOrderTests {
    /// What the app may do by itself, at 0:00 or a little later.
    enum Look: CaseIterable {
        case atItsQueue, bySayingItIsInSight
    }

    /// What else may happen at the filter in the moments around the answer.
    enum Event: CaseIterable {
        /// A flow to a place of its own.
        case opensAnother
        /// One more flow to the place that is asked about.
        case joins
        /// The flow that waits behind the drawn one closes.
        case closes
        /// A flow of a program that has all the holds it may have: its own hold ends at once.
        case findsNoRoom
    }

    /// One order: how many holds are queued, what happens around the answer, and after how many of the filter's
    /// messages the app looks.
    struct Order {
        let queued: Int
        let before: [Event]
        let after: [Event]
        let looks: [(after: Int, look: Look)]
    }

    /// The app looks once, or twice.
    private static func looks(messages: Int, twice: Bool) -> [[(after: Int, look: Look)]] {
        let one = (0 ... messages).flatMap { gap in Look.allCases.map { [(after: gap, look: $0)] } }
        guard twice else { return one }
        return one + one.flatMap { first in
            one.filter { $0[0].after >= first[0].after }.map { first + $0 }
        }
    }

    /// At most one thing before the answer and one after it, with one look and with two. And two things before it,
    /// with one look.
    static let orders: [Order] = (0 ... 2).flatMap { queued in
        let one = Event.allCases.map { [$0] }
        let around = ([[]] + one).flatMap { before in
            ([[]] + one).flatMap { after in
                looks(messages: before.count + 1 + after.count, twice: true).map {
                    Order(queued: queued, before: before, after: after, looks: $0)
                }
            }
        }
        let twoBefore = one.flatMap { first in one.map { first + $0 } }.flatMap { before in
            looks(messages: 3, twice: false).map { Order(queued: queued, before: before, after: [], looks: $0) }
        }
        return around + twoBefore
    }

    /// The two queues in one order of things. All that the app hears of the time around the answer it hears after 0:00,
    /// so a look before the reply ends the answered hold by itself.
    struct Scene {
        private(set) var filter = HoldBench()
        private(set) var app = HoldQueue(settings: .standard, sight: .inSight)
        private(set) var hasGuessed = false
        private var toApp: [(inout HoldQueue) -> Void] = []
        private var joined: HeldFlow?

        /// The most time the messages and the looks of a scene take.
        static let late: Int64 = 60000

        private static let crowd = Holder.otherApp(1)

        /// A flow, held by the person's own rule, that the app hears of at once.
        private mutating func open(_ flow: HeldFlow) throws {
            try app.follow(#require(filter.hold(flow).request))
        }

        init(_ order: Order) throws {
            let first = filter.flow(Holder.signedApp, reason: .rule)
            try open(first)
            filter.clock.advance(seconds: 5)
            let joined = filter.flow(Holder.signedApp, reason: .rule)
            self.joined = joined
            try open(joined)
            filter.clock.advance(seconds: 1)
            for index in 0 ..< order.queued {
                try open(filter.flow(Holder.otherApp(100 + index), reason: .rule))
            }
            if (order.before + order.after).contains(.findsNoRoom) {
                for index in 0 ..< HoldQueue.mostForOneActor {
                    try open(filter.flow(Self.crowd, to: Fixture.named("crowd\(index).example"), reason: .rule))
                }
            }
            filter.clock.advance(microseconds: 23_980_000)
            for event in order.before {
                happen(event)
                filter.clock.advance(microseconds: 4000)
            }
            let answered = try #require(filter.queue.prompt?.hold)
            let reply = filter.answer(answered, .allowOnce([first.flow]))
            toApp.append { $0.follow(reply) }
            for event in order.after {
                filter.clock.advance(microseconds: 4000)
                happen(event)
            }
            filter.clock.advance(microseconds: ManualClock.start + 30_000_000 - filter.clock.now.steady)
            hear(order.looks)
        }

        private mutating func happen(_ event: Event) {
            switch event {
            case .opensAnother: hold(filter.flow(Holder.otherApp(200), reason: .rule))
            case .joins: hold(filter.flow(Holder.signedApp, reason: .rule))
            case .findsNoRoom: hold(filter.flow(Self.crowd, to: Fixture.named("more.example"), reason: .rule))
            case .closes:
                guard let flow = joined?.flow else { return }
                let ends = filter.queue.flowClosed(flow, at: filter.clock.now)
                toApp.append {
                    $0.follow(ends)
                    $0.follow(closed: flow)
                }
            }
        }

        private mutating func hold(_ flow: HeldFlow) {
            let admission = filter.hold(flow)
            toApp.append {
                $0.follow(admission.ends)
                if let request = admission.request {
                    $0.follow(request)
                }
            }
        }

        /// The app takes in what it was sent, and looks when the order says.
        private mutating func hear(_ looks: [(after: Int, look: Look)]) {
            for (index, message) in (toApp.map(Optional.some) + [nil]).enumerated() {
                for look in looks where look.after == index {
                    let ends = switch look.look {
                    case .atItsQueue: app.advance(to: filter.clock.now)
                    case .bySayingItIsInSight: app.setSight(.inSight, at: filter.clock.now)
                    }
                    hasGuessed = hasGuessed || !ends.isEmpty
                    filter.clock.advance(microseconds: 1000)
                }
                message?(&app)
                filter.clock.advance(microseconds: 1000)
            }
            filter.look()
        }

        /// What is different between the two now, or `nil`.
        var difference: String? {
            guard let shown = app.prompt, let named = filter.queue.prompt else {
                return app.prompt == nil && filter.queue.prompt == nil ? nil : "one has a prompt and the other has none"
            }
            guard shown.hold == named.hold, shown.drawn == named.drawn, app.count == filter.queue.count else {
                return "the prompts are of different holds"
            }
            return abs(shown.deadline - named.deadline) <= Self.late ? nil : "the countdowns are apart"
        }
    }

    @Test func `the app and the filter name one hold, whatever comes between an answer and its reply`() throws {
        var guessed = 0
        for order in Self.orders {
            let scene = try Scene(order)
            guessed += scene.hasGuessed ? 1 : 0
            if let difference = scene.difference {
                Issue.record("\(difference): \(order)")
            }
        }
        #expect(guessed > 500, "\(guessed) of \(Self.orders.count) in which the app looked before it heard")
    }

    /// What the app shows has its countdown from when it came on the prompt. An app that was busy for eight seconds
    /// hears of an end from before then, which is of another program's hold and says nothing of this one.
    @Test func `an end that comes late does not move the countdown of what is shown`() throws {
        var filter = HoldBench()
        var app = HoldQueue(settings: .standard, sight: .inSight)
        try app.follow(#require(filter.hold(filter.flow()).request))
        filter.clock.advance(seconds: 6)
        for index in 0 ..< HoldQueue.mostForOneActor {
            let flow = filter.flow(Holder.signedApp, to: Fixture.named("crowd\(index).example"))
            try app.follow(#require(filter.hold(flow).request))
        }
        filter.clock.advance(seconds: 16)
        let late = filter.hold(filter.flow(Holder.signedApp, to: Fixture.named("more.example"))).ends
        #expect(late.map(\.ending) == [.noRoom(.pass)])
        filter.clock.advance(seconds: 8)
        #expect(app.advance(to: filter.clock.now).map(\.hold) == filter.look().map(\.hold))
        let deadline = filter.clock.now.steady + 30_000_000
        #expect(app.prompt?.deadline == deadline)
        app.follow(late)
        #expect(app.prompt?.deadline == deadline)
        #expect(app == filter.queue)
    }
}
