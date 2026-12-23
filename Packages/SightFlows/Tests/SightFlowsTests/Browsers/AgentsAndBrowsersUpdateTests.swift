// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
@testable import SightFlows
import Testing

/// What becomes of the pair in use when a new registry, a new list of browsers or both arrive.
@Suite("An update of the registry or of the listed browsers")
struct AgentsAndBrowsersUpdateTests {
    static let kite = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.kite")
    static let lark = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.lark")
    static let kiteBrowser = listed("EXAMPLETM1", "com.example.kite")
    static let larkBrowser = listed("EXAMPLETM1", "com.example.lark")

    /// The bundled pair: the kite is an agent and the lark a browser.
    static let bundled = MadeRegistry(sequence: 1, [.agent(kite)])

    static func pair() throws -> AgentsAndBrowsers {
        try AgentsAndBrowsers(bundledAgents: bundled.bundled(), bundledBrowsers: [larkBrowser])
    }

    /// Holds a pair to the registry of this sequence, its record of files used, and these browsers.
    static func expect(_ pair: AgentsAndBrowsers, sequence: Int, browsers: [BrowserSignature]) {
        #expect(pair.agents.inUse?.file.sequence == sequence)
        #expect(pair.agents.accepted[.agents]?.sequence == sequence)
        #expect(pair.browsers == browsers)
        #expect(pair.refusal == nil)
    }

    @Test func `a newer registry that names a listed browser is refused, and the older choice stays whole`() throws {
        var pair = try Self.pair()
        let good = try MadeRegistry(sequence: 2, [.agent(Self.kite), .browser(Self.lark)])
            .refreshed(over: Self.bundled, pair.agents.accepted)
        try pair.use(agents: good)
        // The registry lists the lark too now.
        let both = [Self.larkBrowser, Self.larkBrowser]
        Self.expect(pair, sequence: 2, browsers: both)
        #expect(pair.agents.outcome == .refreshed)

        let bad = try MadeRegistry(sequence: 3, [.agent(Self.kite), .agent(Self.lark)])
            .refreshed(over: Self.bundled, pair.agents.accepted)
        #expect(throws: AgentsAndBrowsersRefusal.sharedSignature) { try pair.use(agents: bad) }
        // Not the bundled copy, and no record of the refused file: the next choice is made as if it had never come.
        Self.expect(pair, sequence: 2, browsers: both)
        #expect(pair.agents.inUse?.identity == good.inUse?.identity)
        #expect(pair.agents.outcome == .refreshed)

        let mended = try MadeRegistry(sequence: 3, [.agent(Self.kite)])
            .refreshed(over: Self.bundled, pair.agents.accepted)
        try pair.use(agents: mended)
        Self.expect(pair, sequence: 3, browsers: [Self.larkBrowser])
    }

    @Test func `a newer list that names an agent is refused whole, and the older list stays`() throws {
        var pair = try Self.pair()
        let good = [Self.larkBrowser, listed("EXAMPLETM2", "com.example.web")]
        try pair.use(browsers: good)
        Self.expect(pair, sequence: 1, browsers: good)

        let bad = [listed("EXAMPLETM2", "com.example.other"), Self.kiteBrowser]
        #expect(throws: AgentsAndBrowsersRefusal.sharedSignature) { try pair.use(browsers: bad) }
        Self.expect(pair, sequence: 1, browsers: good)

        let named = [listed("EXAMPLETM2", "com.example.other", "kite")]
        let byPath = try MadeRegistry(sequence: 2, [.agent(.path(folder: "/opt/example/bin", name: "kite"))])
        try pair.use(agents: byPath.bundled())
        #expect(throws: AgentsAndBrowsersRefusal.sharedProgramName) { try pair.use(browsers: named) }
        Self.expect(pair, sequence: 2, browsers: good)
    }

    @Test func `a list past a limit is refused, and the older list stays`() throws {
        var pair = try Self.pair()
        let long = listed("EXAMPLETM2", String(repeating: "a", count: AgentsAndBrowsers.textLimit + 1))
        #expect(throws: AgentsAndBrowsersRefusal.browserTextTooLong) { try pair.use(browsers: [long]) }
        let many = Array(repeating: Self.larkBrowser, count: AgentsAndBrowsers.browserLimit + 1)
        #expect(throws: AgentsAndBrowsersRefusal.tooManyBrowsers) { try pair.use(browsers: many) }
        Self.expect(pair, sequence: 1, browsers: [Self.larkBrowser])
    }

    /// One release turns the kite into a browser and the lark into an agent. Either file alone names one program with
    /// what is in use, so they are asked about together.
    @Test func `two new files that come together are asked about together`() throws {
        let agents = try MadeRegistry(sequence: 2, [.agent(Self.lark)]).bundled()
        let browsers = [Self.kiteBrowser]

        var pair = try Self.pair()
        #expect(throws: AgentsAndBrowsersRefusal.sharedSignature) { try pair.use(agents: agents) }
        #expect(throws: AgentsAndBrowsersRefusal.sharedSignature) { try pair.use(browsers: browsers) }
        Self.expect(pair, sequence: 1, browsers: [Self.larkBrowser])

        try pair.use(agents: agents, browsers: browsers)
        Self.expect(pair, sequence: 2, browsers: browsers)
    }

    @Test func `two new files that name one program are both refused, and either may still be used alone`() throws {
        var pair = try Self.pair()
        let finch = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.finch")
        let agents = try MadeRegistry(sequence: 2, [.agent(finch)]).bundled()
        let browsers = [listed("EXAMPLETM1", "com.example.finch")]
        #expect(throws: AgentsAndBrowsersRefusal.sharedSignature) {
            try pair.use(agents: agents, browsers: browsers)
        }
        Self.expect(pair, sequence: 1, browsers: [Self.larkBrowser])

        var other = pair
        try pair.use(agents: agents)
        Self.expect(pair, sequence: 2, browsers: [Self.larkBrowser])
        try other.use(browsers: browsers)
        Self.expect(other, sequence: 1, browsers: browsers)
    }

    /// A test over the bundled files keeps a release from having such a pair (`BundledListsTests`). If one has it all
    /// the same, both are used, since no agent known or no browser known would be worse.
    @Test func `a bundled pair that names one program is used, says so, and can be mended`() throws {
        var pair = try AgentsAndBrowsers(bundledAgents: Self.bundled.bundled(), bundledBrowsers: [Self.kiteBrowser])
        #expect(pair.refusal == .sharedSignature)
        #expect(pair.agents.inUse?.file.sequence == 1)
        #expect(pair.browsers == [Self.kiteBrowser])

        let still = try MadeRegistry(sequence: 2, [.agent(Self.kite, Self.lark)]).bundled()
        #expect(throws: AgentsAndBrowsersRefusal.sharedSignature) { try pair.use(agents: still) }
        #expect(pair.agents.inUse?.file.sequence == 1)

        try pair.use(browsers: [Self.larkBrowser])
        Self.expect(pair, sequence: 1, browsers: [Self.larkBrowser])
    }

    /// Many offers in turn, over so few programs that they often name one: held to a judge that works from what was
    /// offered and not from what was read.
    @Test func `whatever is offered, in whatever order, the pair in use never names one`() throws {
        var answers: [AgentsAndBrowsersRefusal?: Int] = [:]
        for seed in 1 ... UInt64(40) {
            var random = SeededGenerator(seed: seed)
            var judge = OffersJudge()
            var pair = AgentsAndBrowsers(bundledAgents: MadeRegistry.none(), bundledBrowsers: [])
            for sequence in 1 ... 100 {
                let offer = OffersJudge.Offer(sequence: sequence, &random)
                let expected = judge.answer(offer)
                let agents = try offer.registry?.bundled()
                var refusal: AgentsAndBrowsersRefusal?
                do throws(AgentsAndBrowsersRefusal) {
                    try pair.use(agents: agents, browsers: offer.browsers)
                } catch {
                    refusal = error
                }
                answers[refusal, default: 0] += 1
                #expect(refusal == expected)
                #expect(pair.refusal == nil)
                #expect(pair.agents.inUse?.file.sequence == judge.sequence)
                #expect(pair.browsers == judge.browsers)
            }
        }
        // Of 4,000 offers, enough of each answer that none is held by a handful.
        for answer in [nil, AgentsAndBrowsersRefusal.sharedSignature, .sharedProgramName] {
            #expect(answers[answer, default: 0] > 100, "\(String(describing: answer)): \(answers)")
        }
    }
}

/// What a pair should do with each offer, by comparing every rule with every browser as they were offered.
struct OffersJudge {
    /// A new registry of one agent and perhaps a browser, a new list, or both.
    struct Offer {
        let sequence: Int
        var rule: MadeRegistry.Rule?
        /// The browser the new registry lists itself.
        var own: BrowserSignature?
        var browsers: [BrowserSignature]?

        init(sequence: Int, _ random: inout SeededGenerator) {
            self.sequence = sequence
            let what = Int.random(in: 0 ..< 3, using: &random)
            if what != 1 {
                let name = Self.name(&random)
                rule = Bool.random(using: &random)
                    ? .signature(team: Self.team(&random), identifier: name)
                    : .path(folder: "/opt/example", name: name)
                let web = listed(
                    Self.team(&random), Self.name(&random), Bool.random(using: &random) ? Self.name(&random) : nil
                )
                // The reader refuses a file in which both have one signature.
                if Bool.random(using: &random), rule != Self.signature(web) {
                    own = web
                }
            }
            if what != 0 {
                browsers = (0 ..< Int.random(in: 0 ... 2, using: &random)).map { _ in
                    listed(
                        Bool.random(using: &random) ? Self.team(&random) : nil,
                        Self.name(&random),
                        Bool.random(using: &random) ? Self.name(&random) : nil
                    )
                }
            }
        }

        /// The file of the new registry, when there is one.
        var registry: MadeRegistry? {
            guard let rule else { return nil }
            var entries = [MadeRegistry.Entry.agent(rule)]
            if let own {
                var web = MadeRegistry.Entry.browser(Self.signature(own))
                if let name = own.programName {
                    web.rules.append(.path(folder: "/Applications/Example.app", name: name))
                }
                entries.append(web)
            }
            return MadeRegistry(sequence: sequence, entries)
        }

        private static func signature(_ browser: BrowserSignature) -> MadeRegistry.Rule {
            .signature(team: browser.teamIdentifier ?? "", identifier: browser.signingIdentifier)
        }

        private static func team(_ random: inout SeededGenerator) -> String {
            Bool.random(using: &random) ? "EXAMPLETM1" : "EXAMPLETM2"
        }

        private static func name(_ random: inout SeededGenerator) -> String {
            ["kite", "lark", "finch"][Int.random(in: 0 ..< 3, using: &random)]
        }
    }

    /// What is in use: the registry's agent, its browser and its sequence, and the browsers listed elsewhere.
    private var rule: MadeRegistry.Rule?
    private var own: BrowserSignature?
    private(set) var sequence: Int?
    private var elsewhere: [BrowserSignature] = []

    /// Every browser in use, the registry's own first.
    var browsers: [BrowserSignature] {
        (own.map { [$0] } ?? []) + elsewhere
    }

    /// Why an offer is refused, or `nil` for one that is then in use.
    mutating func answer(_ offer: Offer) -> AgentsAndBrowsersRefusal? {
        let next = offer.rule ?? rule
        let nextOwn = offer.rule == nil ? own : offer.own
        let nextElsewhere = offer.browsers ?? elsewhere
        for browser in (nextOwn.map { [$0] } ?? []) + nextElsewhere {
            switch next {
            case .signature(browser.teamIdentifier, browser.signingIdentifier): return .sharedSignature
            case .path(_, browser.programName): return .sharedProgramName
            default: continue
            }
        }
        if offer.rule != nil {
            sequence = offer.sequence
        }
        rule = next
        own = nextOwn
        elsewhere = nextElsewhere
        return nil
    }
}
