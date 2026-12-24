// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import Testing

/// The list of browsers in use is made from a pair that was asked about (`AgentsAndBrowsers`). This file sees only what
/// the app sees of the package: that no other list can be made there is what the package does not say aloud.
@Suite("A list of browsers made from a pair")
struct BrowserListPairTests {
    private static let agentRule = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.agent")
    private static let webRule = MadeRegistry.Rule.signature(team: "EXAMPLETM2", identifier: "com.example.web")

    /// A registry with an agent and a browser, beside one browser listed elsewhere.
    private static func pair() throws -> AgentsAndBrowsers {
        try AgentsAndBrowsers(
            bundledAgents: MadeRegistry([.agent(agentRule), .browser(webRule)]),
            bundledBrowsers: [listed(nil, "com.example.web-part", "web-part")]
        )
    }

    /// Whether a list says that a program so signed is a browser, wherever it is.
    private static func names(_ list: BrowserList, _ team: String?, _ identifier: String) -> Bool {
        let signing = SigningIdentity(
            signingIdentifier: ObservedString(identifier),
            teamIdentifier: team.map { ObservedString($0) },
            isPlatformBinary: team == nil,
            isAdHoc: false,
            validity: .anchoredToApple
        )
        return !list.keepsFarEnds(ofProgramAt: .known(ObservedString("/opt/example/program")), signing: .known(signing))
    }

    @Test func `a list has the bundles it is given and the signatures of the pair`() throws {
        let bundle = "/Applications/Example Opener.app"
        let list = try BrowserList(bundlePaths: [ObservedString(bundle)], signaturesOf: Self.pair())
        #expect(Self.names(list, "EXAMPLETM2", "com.example.web"))
        #expect(Self.names(list, nil, "com.example.web-part"))
        #expect(!Self.names(list, "EXAMPLETM1", "com.example.agent"))
        #expect(!list.keepsFarEnds(
            ofProgramAt: .known(ObservedString(bundle + "/Contents/MacOS/Opener")), signing: .unknown(.notCovered)
        ))
    }

    /// The registry in use changes, and with it what a list made from the pair names and what recognizes its agents.
    @Test func `the list and the matcher of a pair come from the same registry`() throws {
        var pair = try Self.pair()
        #expect(pair.checkedMatcher.registry.sequence == 1)
        let next = MadeRegistry(sequence: 2, [.agent(Self.webRule), .browser(Self.agentRule)])
        try pair.use(agents: next.refreshed(
            over: MadeRegistry([.agent(Self.agentRule), .browser(Self.webRule)]), pair.agents.accepted
        ))
        #expect(pair.checkedMatcher.registry.sequence == 2)
        #expect(pair.checkedMatcher.identity == pair.agents.inUse?.identity)
        let list = BrowserList(bundlePaths: [], signaturesOf: pair)
        #expect(Self.names(list, "EXAMPLETM1", "com.example.agent"))
        #expect(!Self.names(list, "EXAMPLETM2", "com.example.web"))
    }

    @Test func `with no registry in use nothing is recognized, and the browsers listed elsewhere stay`() {
        let pair = AgentsAndBrowsers(withNoRegistryBeside: [listed("EXAMPLETM2", "com.example.web")])
        #expect(pair.checkedMatcher.registry.entries.isEmpty)
        #expect(Self.names(BrowserList(bundlePaths: [], signaturesOf: pair), "EXAMPLETM2", "com.example.web"))
    }
}
