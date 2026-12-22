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
    static func item(_ held: HeldFlow, _ ending: HoldEnding) -> ReviewItem {
        let hold = WaitingHold(
            id: HoldID(rawValue: Fixture.id(1)),
            first: held,
            terms: HoldTerms(settings: .standard, for: held)
        )
        let end = HoldEnd(hold, ending, at: held.paused.moved(toSteady: held.paused.steady + 30_000_000))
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
        let offers = Set(item.offers)
        switch ending.verdict {
        case .stop: #expect(offers == Self.permits)
        default: #expect(offers.contains(.stop))
        }
        #expect(item.ending == ending)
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

    static func site(_ actor: FlowActor, isBrowser: Bool, isOtherAccount: Bool = false) -> HeldFlow {
        var bench = HoldBench()
        let site = Fixture.destination(
            [Fixture.name("site.example"), Fixture.name("claimed.example", .tlsClientHello)],
            address: Address.v4("198.51.100.77"),
            port: 8443
        )
        return bench.flow(
            actor, to: site, isOtherAccount: isOtherAccount, isBrowser: isBrowser, reason: .rule, rule: ruleID
        )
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

    /// Its address is kept, with no name and no rule that would give the name away (`docs/decisions.md` #62 a).
    @Test func `another account's hold is stored with its address and no name`() throws {
        let other = Self.site(Holder.session(), isBrowser: false, isOtherAccount: true)
        let coded = try Self.stored(other)
        for trace in ["site.example", "claimed.example", Self.ruleID.rawValue.uuidString] {
            #expect(!coded.contains(trace), "\(trace)")
        }
        let bare = Fixture.destination(address: Address.v4("198.51.100.77"), port: 8443)
        #expect(HoldRecord(other).place == .withoutName(bare))
        #expect(Self.item(other, .timedOut(.stop)).offers == [.allowForSession, .allowForOneHour])
        // A browser's says nothing of where, whoever runs it.
        let browser = Self.site(.app(signature: Holder.app), isBrowser: true, isOtherAccount: true)
        #expect(HoldRecord(browser).place == .notKept)
    }

    @Test func `the live prompt of a browser's hold names the site`() {
        var bench = HoldBench()
        let browser = Self.site(.app(signature: Holder.app), isBrowser: true)
        bench.hold(browser)
        #expect(bench.queue.prompt?.first.key.destination == browser.key.destination)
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
