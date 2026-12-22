// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Every hold that ends leaves an item that offers the other choice, and holds only what may be stored.
@Suite("Review items")
struct ReviewItemTests {
    static func item(_ held: HeldFlow, _ ending: HoldEnding, at moment: HoldMoment? = nil) -> ReviewItem {
        let hold = WaitingHold(
            id: HoldID(rawValue: Fixture.id(1)),
            first: held,
            terms: HoldTerms(settings: .standard, for: held)
        )
        let end = HoldEnd(hold, ending, at: moment ?? held.paused.moved(toSteady: held.paused.steady + 30_000_000))
        return ReviewItem(id: ReviewItemID(rawValue: Fixture.id(2)), end)
    }

    static func held(
        _ actor: FlowActor = Holder.session(),
        reason: ReasonCode = .scored,
        rule: RuleID? = nil,
        isBrowser: Bool = false
    ) -> HeldFlow {
        var bench = HoldBench()
        return bench.flow(actor, isBrowser: isBrowser, reason: reason, rule: rule)
    }

    static let permits: Set<ReviewAction> = [.addToScope, .allowForSession, .allowForOneHour]

    @Test(arguments: HoldEnding.samples)
    func `every ending leaves an item that offers the other choice`(_ ending: HoldEnding) {
        let item = Self.item(Self.held(), ending)
        // To let such flows through next time if these were stopped, and to stop them whatever became of these.
        let offers = Set(item.offers)
        #expect(ending.verdict != .stop || offers.isSuperset(of: Self.permits))
        #expect(offers.contains(.stop))
        #expect(item.cause == .held(ending, wasShown: ending.isPersons))
        #expect(item.firstSeen == item.record.paused.wall)
        #expect(item.lastSeen == item.firstSeen.adding(microseconds: 30_000_000))
    }

    @Test func `an answer that lasts is not offered again`() {
        let grant = GrantID(rawValue: Fixture.id(3))
        #expect(Self.item(Self.held(), .allowedOnce).offers == ReviewAction.allCases)
        #expect(Self.item(Self.held(), .allowedForSession(grant)).offers == [.addToScope, .stop])
        #expect(Self.item(Self.held(), .addedToScope).offers == [.stop])
    }

    @Test func `an item offers only what would change the next answer`() {
        let rule = Self.held(reason: .rule, rule: RuleID(rawValue: Fixture.id(4)))
        #expect(Self.item(rule, .timedOut(.stop)).offers == [.allowForSession, .allowForOneHour])
        #expect(Self.item(rule, .allowedOnce).offers == [.allowForSession, .allowForOneHour])
        #expect(Self.item(Self.held(reason: .alwaysAsk), .allowedOnce).offers == [
            .allowForSession, .allowForOneHour, .stop,
        ])
        let app = Self.held(.app(signature: Holder.app))
        #expect(Self.item(app, .timedOut(.pass)).offers == [.addToScope, .allowForOneHour, .stop])
        #expect(Self.item(Self.held(.program), .timedOut(.pass)).offers.isEmpty)
        // Only a grant that names the session stands against an enclosing session's limits.
        #expect(Self.item(Self.held(reason: .outerSession), .timedOut(.stop)).offers == [.allowForSession, .stop])
        #expect(Self.item(Self.held(.system(strength: .observed), reason: .outerSession), .timedOut(.stop))
            .offers == [.stop])
    }

    static let destinations: [(FlowDestination, [ReviewAction])] = [
        (Places.database, [.addToScope, .stop]), (Places.unheld, []), (Places.nowhere, []),
        (Fixture.at(Fixture.documentationAddress), ReviewAction.allCases),
    ]

    @Test(arguments: destinations)
    func `an item offers nothing that would reach wider than its destination`(
        _ destination: FlowDestination,
        offers: [ReviewAction]
    ) {
        var bench = HoldBench()
        #expect(Self.item(bench.flow(to: destination), .timedOut(.stop)).offers == offers)
    }

    @Test func `an item says whether the person was ever shown its hold`() throws {
        var bench = HoldBench()
        bench.hold(bench.flow(to: Fixture.named("a.example")))
        bench.hold(bench.flow(to: Fixture.named("b.example")))
        bench.hold(bench.flow(reason: .rule))
        bench.clock.advance(seconds: 60)
        let items = bench.look().map { ReviewItem(id: ReviewItemID(rawValue: Fixture.id(2)), $0) }
        #expect(items.map(\.cause) == [
            .held(.timedOut(.stop), wasShown: true),
            .held(.timedOut(.stop), wasShown: true),
            .held(.timedOut(.stop), wasShown: false),
        ])
        var alone = HoldBench(hasApp: false)
        let end = try #require(alone.hold(alone.flow()).ends.first)
        let item = ReviewItem(id: ReviewItemID(rawValue: Fixture.id(2)), end)
        #expect(item.cause == .held(.noApp(.stop), wasShown: false))
    }

    @Test(arguments: [-86400, -1, 0, 86400])
    func `an item's last time is never before its first`(_ seconds: Int64) throws {
        var bench = HoldBench()
        let held = bench.flow()
        bench.clock.setWall(bySeconds: seconds)
        var item = Self.item(held, .keptStopped, at: bench.clock.now)
        let expected = held.paused.wall.adding(microseconds: max(seconds, 0) * 1_000_000)
        #expect(item.firstSeen == held.paused.wall)
        #expect(item.lastSeen == expected)
        try item.count(KeptStop(hold: #require(item.hold), flow: held.flow, stopped: bench.clock.now))
        #expect(item.lastSeen == expected)
        #expect(item.flows == 2)
    }

    @Test(arguments: HoldEnding.samples)
    func `only the person's own pause goes to history`(_ ending: HoldEnding) {
        #expect(Self.item(Self.held(), ending).place == (ending == .stoppedByPause ? .history : .queue))
    }

    @Test func `a retry stopped by the same answer is counted on the item it left`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        bench.hold(bench.flow())
        let end = try #require(bench.answer(hold, .keepStopped).ends.first)
        var item = ReviewItem(id: ReviewItemID(rawValue: Fixture.id(2)), end)
        #expect(item.flows == 2)
        let offers = item.offers
        bench.clock.advance(seconds: 40)
        let stop = try #require(bench.hold(bench.flow()).keptStop)
        item.count(stop)
        #expect(item.flows == 3)
        #expect(item.lastSeen == bench.clock.now.wall)
        #expect(item.firstSeen == end.record.paused.wall)
        #expect(item.offers == offers)
        let before = item
        item.count(KeptStop(hold: HoldID(rawValue: Fixture.id(9)), flow: stop.flow, stopped: stop.stopped))
        #expect(item == before)
    }

    // MARK: Browsers (`docs/decisions.md` #98)

    /// Everything a hold leaves that may be stored or journaled, coded.
    static func stored(_ held: HeldFlow) throws -> String {
        var bench = HoldBench()
        let hold = try bench.wait(held)
        let ends = bench.answer(hold, .keepStopped).ends
        let stop = KeptStop(hold: hold, flow: held.flow, stopped: held.paused)
        let items = HoldEnding.samples.map { item(held, $0) }
        return try coded(items) + coded(ends) + coded(stop)
    }

    static func coded(_ value: some Encodable) throws -> String {
        try #require(String(bytes: JSONEncoder().encode(value), encoding: .utf8))
    }

    static let ruleID = RuleID(rawValue: Fixture.id(0xABCDE))

    static func site(_ actor: FlowActor, isBrowser: Bool) -> HeldFlow {
        var bench = HoldBench()
        let site = Fixture.destination(
            [Fixture.name("site.example"), Fixture.name("claimed.example", .tlsClientHello)],
            address: Address.v4("198.51.100.77"),
            port: 8443
        )
        return bench.flow(actor, to: site, isBrowser: isBrowser, reason: .rule, rule: ruleID)
    }

    @Test func `nothing stored about a browser's hold says where it went or which rule held it`() throws {
        let address = try Self.coded(Address.v4("198.51.100.77"))
        let traces = ["site.example", "claimed.example", address, "8443", Self.ruleID.rawValue.uuidString, "names"]
        let browser = Self.site(.app(signature: Holder.app), isBrowser: true)
        let coded = try Self.stored(browser)
        for trace in traces {
            #expect(!coded.contains(trace), "\(trace)")
        }
        #expect(coded.contains("notKept"))
        for ending in HoldEnding.samples {
            #expect(Self.item(browser, ending).offers.isEmpty)
        }
        // The same flow of another app is kept whole, so the check above looks for what would be there.
        let kept = try Self.stored(Self.site(.app(signature: Holder.app), isBrowser: false))
        for trace in traces {
            #expect(kept.contains(trace), "\(trace)")
        }
    }

    @Test func `a browser inside an agent's session is kept like any other`() {
        let inside = Self.site(Holder.session(), isBrowser: true)
        #expect(HoldRecord(inside).place == .kept(inside.key.destination, rule: Self.ruleID))
    }

    /// No record is made of another person's program. Were one made by mistake, it would say nothing of where.
    @Test(arguments: [false, true])
    func `a record of another person's program would name no place`(_ isBrowser: Bool) {
        var bench = HoldBench()
        #expect(HoldRecord(bench.flow(isOtherAccount: true, isBrowser: isBrowser)).place == .notKept)
    }

    /// A web view's flows have its app's subject. The app's own record says where the app went, so the view's flow is
    /// never among what is stored beside it, whichever came first and whatever happens to the hold.
    @Test(arguments: [Holder.signedApp, .possibleAgent(signature: Holder.app), .system(strength: .observed)], [
        true, false,
    ])
    func `a web view's flow is never stored beside where its app went`(_ actor: FlowActor, viewFirst: Bool) throws {
        var bench = HoldBench()
        let view = bench.flow(actor, isBrowser: true, reason: .rule, rule: Self.ruleID)
        let app = bench.flow(actor, reason: .rule, rule: Self.ruleID)
        let hold = try bench.wait(viewFirst ? view : app)
        _ = try bench.wait(viewFirst ? app : view)
        let ends = bench.answer(hold, .keepStopped).ends
        #expect(ends.count == 2)
        let retry = bench.flow(actor, isBrowser: true, reason: .rule, rule: Self.ruleID)
        let stop = try #require(bench.hold(retry).keptStop)
        for end in ends {
            let coded = try Self.coded(end)
            #expect(coded.contains("drop.example") == !end.flows.contains(view.flow))
            #expect(coded.contains(view.flow.rawValue.uuidString) == !coded.contains("drop.example"))
            #expect(end.record.place == .notKept || end.hold != stop.hold)
        }
    }

    @Test func `the live prompt of a browser's hold names the site`() {
        var bench = HoldBench()
        let browser = Self.site(.app(signature: Holder.app), isBrowser: true)
        bench.hold(browser)
        #expect(bench.queue.prompt?.first.key.destination == browser.key.destination)
    }

    /// The entry is the person's own rule, so it names the site. Nothing that is kept of the hold does.
    @Test func `a browser's hold answered with Add to scope names the site in the scope alone`() throws {
        var bench = HoldBench()
        let site = Fixture.named("site.example")
        let hold = try bench.wait(bench.flow(Holder.signedApp, to: site, isBrowser: true, reason: .onNewFloor))
        let rule = try Self.coded(bench.addition())
        #expect(rule.contains("site.example"))
        let ends = try bench.choose(.addToScope).ends
        #expect(ends.map(\.hold) == [hold])
        #expect(ends.map(\.ending) == [.addedToScope])
        let items = ends.map { ReviewItem(id: ReviewItemID(rawValue: Fixture.id(2)), $0) }
        let kept = try Self.coded(ends) + Self.coded(items)
        #expect(!kept.contains("site.example"))
    }

    // MARK: Amounts

    @Test(arguments: [
        (HoldAmount.atStart, true),
        (.midFlow(alreadySent: 0, attempted: .known(1_200_000)), true),
        (.midFlow(alreadySent: 1, attempted: .known(1_200_000)), false),
        (.midFlow(alreadySent: 4096, attempted: .unknown(.notReported)), false),
    ])
    func `only a hold with nothing sent may be called before any data left`(_ amount: HoldAmount, isBefore: Bool) {
        #expect(amount.isBeforeAnyData == isBefore)
    }
}
