// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
@testable import SightFlows
import Testing

/// How a refreshed registry comes into use beside the listed browsers, and what may take its place.
@Suite("A refreshed registry and the listed browsers")
struct AgentsAndBrowsersRefreshedTests {
    static let kite = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.kite")
    static let lark = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.lark")
    static let larkBrowser = listed("EXAMPLETM1", "com.example.lark")
    static let other = listed("EXAMPLETM2", "com.example.web")

    static let bundled = MadeRegistry(sequence: 2, [.agent(kite)])
    /// Only the refreshed registry lists the lark.
    static let five = MadeRegistry(sequence: 5, [.agent(kite), .browser(lark)])

    /// A pair with the refreshed registry in use.
    static func pair() throws -> AgentsAndBrowsers {
        var pair = try AgentsAndBrowsers(bundledAgents: bundled, bundledBrowsers: [])
        try pair.use(agents: five.refreshed(over: bundled, pair.agents.accepted))
        expectFive(pair)
        return pair
    }

    /// Holds a pair to the refreshed registry with everything it brought.
    static func expectFive(_ pair: AgentsAndBrowsers, elsewhere: [BrowserSignature] = []) {
        #expect(pair.agents.inUse?.file.sequence == 5)
        #expect(pair.agents.outcome == .refreshed)
        #expect(pair.agents.accepted[.agents]?.sequence == 5)
        #expect(pair.browsers == [larkBrowser] + elsewhere)
    }

    /// The app has both copies when it starts. The pair takes the bundled one's bytes and no choice, so the refreshed
    /// one can only be offered to it.
    @Test func `a pair starts from the bundled copy, and a refreshed one is asked about before it is used`() throws {
        let clashing = MadeRegistry(sequence: 6, [.agent(Self.kite, Self.lark)])
        // What the last run used, and kept.
        let kept = try clashing.refreshed(over: Self.bundled).accepted
        var pair = try AgentsAndBrowsers(bundledAgents: Self.bundled, kept, bundledBrowsers: [Self.larkBrowser])
        #expect(pair.refusal == nil)
        #expect(pair.agents.inUse?.file.sequence == 2)
        #expect(pair.agents.accepted == kept)

        let offered = try clashing.refreshed(over: Self.bundled, pair.agents.accepted)
        #expect(throws: AgentsAndBrowsersRefusal.sharedSignature) { try pair.use(agents: offered) }
        #expect(pair.agents.inUse?.file.sequence == 2)
        try pair.use(agents: offered, browsers: [])
        #expect(pair.agents.inUse?.file.sequence == 6)
    }

    @Test func `a spoiled download takes neither the refreshed registry nor its browsers away`() throws {
        var pair = try Self.pair()
        let six = MadeRegistry(sequence: 6, [.agent(Self.kite), .browser(Self.lark)])
        let spoiled = try six.spoiled(over: Self.bundled, pair.agents.accepted)
        #expect(throws: AgentsAndBrowsersRefusal.notRefreshed) { try pair.use(agents: spoiled) }
        Self.expectFive(pair)
        #expect(try AgentsAndBrowsersOwnListTests.decision(ofLarkIn: pair) == .browser)

        // The same file, whole this time.
        try pair.use(agents: six.refreshed(over: Self.bundled, pair.agents.accepted))
        #expect(pair.agents.inUse?.file.sequence == 6)
    }

    /// Whatever the outcome says of it: no copy offered, the bundled one offered again, or none fit to use.
    @Test func `only a refreshed registry takes the place of a refreshed one`() throws {
        var pair = try Self.pair()
        let choices = try [
            Self.bundled.bundled(pair.agents.accepted),
            MadeRegistry(sequence: 9, [.browser(Self.lark)]).bundled(pair.agents.accepted),
            MadeRegistry.none(),
        ]
        for choice in choices {
            #expect(throws: AgentsAndBrowsersRefusal.notRefreshed) { try pair.use(agents: choice) }
            Self.expectFive(pair)
        }
    }

    @Test func `a list that comes with such a choice is refused with it, and may be used alone`() throws {
        var pair = try Self.pair()
        let spoiled = try Self.five.spoiled(over: Self.bundled, pair.agents.accepted)
        #expect(throws: AgentsAndBrowsersRefusal.notRefreshed) {
            try pair.use(agents: spoiled, browsers: [Self.other])
        }
        Self.expectFive(pair)
        try pair.use(browsers: [Self.other])
        Self.expectFive(pair, elsewhere: [Self.other])
    }

    /// Nothing is lost then, and the outcome in use says what became of the download.
    @Test func `a spoiled download before any refreshed registry was used leaves the bundled one`() throws {
        var pair = try AgentsAndBrowsers(bundledAgents: Self.bundled, bundledBrowsers: [Self.other])
        try pair.use(agents: Self.five.spoiled(over: Self.bundled, pair.agents.accepted))
        #expect(pair.agents.inUse?.file.sequence == 2)
        #expect(pair.agents.outcome == .refreshedNotVerified)
        #expect(pair.browsers == [Self.other])
    }
}
