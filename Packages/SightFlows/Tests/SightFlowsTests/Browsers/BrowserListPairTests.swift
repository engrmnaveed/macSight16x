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

    /// Whether a list says that a program so signed is a browser, there or wherever it is.
    private static func names(
        _ list: BrowserList, _ team: String?, _ identifier: String, at path: String = "/opt/example/program"
    ) -> Bool {
        let signing = SigningIdentity(
            signingIdentifier: ObservedString(identifier),
            teamIdentifier: team.map { ObservedString($0) },
            isPlatformBinary: team == nil,
            isAdHoc: false,
            validity: .anchoredToApple
        )
        return !list.keepsFarEnds(ofProgramAt: .known(ObservedString(path)), signing: .known(signing))
    }

    /// The three ways an app comes to the list (`../decisions.md` #175). There is no fourth to hand anything in by.
    @Test func `a list has the default browser, the apps the person added and the signatures of the pair`() throws {
        let list = try BrowserList(
            own: [BrowserPlace(#require(BrowserApp(MadeApps.app("Own", nil))), signer: .team("EXAMPLETM9"))],
            defaultBrowser: [#require(BrowserApp(MadeApps.app("Default", "com.example.default")))],
            added: [#require(BrowserApp(MadeApps.app("Added", "com.example.added")))],
            signaturesOf: Self.pair()
        )
        #expect(Self.names(list, "EXAMPLETM2", "com.example.web"))
        #expect(Self.names(list, nil, "com.example.web-part"))
        #expect(!Self.names(list, "EXAMPLETM1", "com.example.agent"))
        // Each place covers what is signed by the signer that was given with it, or by the app's own team.
        let signers = ["Own": "EXAMPLETM9", "Default": "EXAMPLETM1", "Added": "EXAMPLETM1"]
        for app in ["Own", "Default", "Added", "Other"] {
            let program = "/Applications/Example \(app).app/Contents/MacOS/Helper"
            for team in ["EXAMPLETM1", "EXAMPLETM9"] {
                let isListed = Self.names(list, team, "com.example.app", at: program)
                #expect(isListed == (team == signers[app]), "\(app), \(team)")
            }
        }
        // The person's own are known by their signature too, wherever they are.
        for (app, isListed) in [("default", true), ("added", true), ("other", false)] {
            #expect(Self.names(list, "EXAMPLETM1", "com.example.\(app)") == isListed, "\(app)")
        }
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
        let list = BrowserList(own: [], defaultBrowser: [], added: [], signaturesOf: pair)
        #expect(Self.names(list, "EXAMPLETM1", "com.example.agent"))
        #expect(!Self.names(list, "EXAMPLETM2", "com.example.web"))
    }

    @Test func `with no registry in use nothing is recognized, and the browsers listed elsewhere stay`() {
        let pair = AgentsAndBrowsers(withNoRegistryBeside: [listed("EXAMPLETM2", "com.example.web")])
        #expect(pair.checkedMatcher.registry.entries.isEmpty)
        let list = BrowserList(own: [], defaultBrowser: [], added: [], signaturesOf: pair)
        #expect(Self.names(list, "EXAMPLETM2", "com.example.web"))
    }
}
