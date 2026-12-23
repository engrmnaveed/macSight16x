// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// The browsers a registry lists itself (`../decisions.md` #98): they come into use and go out of it with the registry,
/// and nobody has to read them out of it and pass them in.
@Suite("The browsers the registry in use lists itself")
struct AgentsAndBrowsersOwnListTests {
    static let kite = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.kite")
    static let lark = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.lark")
    static let kiteBrowser = listed("EXAMPLETM1", "com.example.kite")
    static let larkBrowser = listed("EXAMPLETM1", "com.example.lark")
    static let other = listed("EXAMPLETM2", "com.example.web")

    /// A pair whose bundled registry is this one, with nothing listed elsewhere unless it is said.
    static func pair(_ entries: MadeRegistry.Entry..., elsewhere: [BrowserSignature] = []) throws -> AgentsAndBrowsers {
        try AgentsAndBrowsers(bundledAgents: MadeRegistry(entries).bundled(), bundledBrowsers: elsewhere)
    }

    static func next(_ sequence: Int, _ entries: MadeRegistry.Entry...) throws -> DataFileChoice<AgentRegistry> {
        try MadeRegistry(sequence: sequence, entries).bundled()
    }

    /// What is said of the lark, connecting outside any session, by the list made from a pair.
    static func decision(ofLarkIn pair: AgentsAndBrowsers) throws -> BrowserDecision {
        let path = ObservedString("/opt/example/bin/lark")
        let attribution = try FlowAttribution(
            process: FlowProcess(
                key: Fixture.processKey,
                path: .known(path),
                name: .unknown(.notReported),
                signing: .known(MadeProcess.signature("com.example.lark", team: "EXAMPLETM1")),
                parent: .unknown(.notReported),
                account: .unknown(.notReported)
            ),
            actor: FlowActor(of: .program(path: path), sessionKind: nil),
            session: nil,
            strength: .observed,
            chainComplete: nil,
            rootRunning: nil,
            joinFlags: [],
            tool: .subjectItself
        )
        let list = BrowserList(bundlePaths: [], signatures: pair.browsers)
        return BrowserRule.decision(for: BrowserEvidence(attribution), in: list)
    }

    /// An entry does not say which of its programs has which signature, so each signature has each name.
    @Test func `every signature of every entry for a browser is listed, with each name its paths give`() throws {
        let pair = try Self.pair(
            .browser(
                .path(folder: "/Applications/Example.app/Contents/MacOS", name: "example-web"), Self.kite,
                .path(folder: "/Applications/Example.app/Contents/Helpers", name: "example-helper"), Self.lark
            ),
            .agent(.signature(team: "EXAMPLETM3", identifier: "com.example.agent")),
            MadeRegistry.Entry(
                kind: .app, surface: .desktop, startsSessions: false,
                rules: [.signature(team: "EXAMPLETM3", identifier: "com.example.app")]
            ),
            // With paths alone it lists nothing: a browser is known by who signed it.
            .browser(.path(folder: "/Applications/Example Two.app/Contents/MacOS", name: "example-two")),
            // The surface alone says so, whatever the entry's kind.
            MadeRegistry.Entry(
                kind: .agent, surface: .browser, startsSessions: false,
                rules: [.signature(team: "EXAMPLETM2", identifier: "com.example.web")]
            )
        )
        #expect(pair.browsers == [
            listed("EXAMPLETM1", "com.example.kite", "example-web"),
            listed("EXAMPLETM1", "com.example.kite", "example-helper"),
            listed("EXAMPLETM1", "com.example.lark", "example-web"),
            listed("EXAMPLETM1", "com.example.lark", "example-helper"),
            Self.other,
        ])
        #expect(pair.refusal == nil)
    }

    /// A registry at its reader's limits may list more than may be passed in, and is used all the same.
    @Test func `the limit on what is passed in is not one on what a registry lists`() throws {
        let entries = (1 ... RegistryLimits.entries).map { entry in
            MadeRegistry.Entry(kind: .app, surface: .browser, startsSessions: false, rules: (1 ... 4).flatMap { rule in
                [
                    MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.\(entry)-\(rule)"),
                    .path(folder: "/opt/\(entry)", name: "web-\(rule)"),
                ]
            })
        }
        var pair = try Self.pair(.agent(Self.kite))
        let full = Array(repeating: Self.other, count: AgentsAndBrowsers.browserLimit)
        try pair.use(agents: MadeRegistry(sequence: 2, entries).bundled(), browsers: full)
        #expect(pair.browsers.count == entries.count * 16 + full.count)
        #expect(pair.refusal == nil)
    }

    @Test func `a browser that a new registry lists is in use with it, and its far ends are not kept`() throws {
        var pair = try Self.pair(.agent(Self.kite))
        #expect(try Self.decision(ofLarkIn: pair) == .kept(.signature))

        try pair.use(agents: Self.next(2, .agent(Self.kite), .browser(Self.lark)))
        #expect(pair.browsers == [Self.larkBrowser])
        #expect(try Self.decision(ofLarkIn: pair) == .browser)

        try pair.use(agents: Self.next(3, .agent(Self.kite)))
        #expect(pair.browsers.isEmpty)
        #expect(try Self.decision(ofLarkIn: pair) == .kept(.signature))
    }

    @Test func `an agent with the file name of a browser in the same registry is refused`() throws {
        let agent = MadeRegistry.Entry.agent(.path(folder: "/opt/example/bin", name: "example-web"))
        let web = MadeRegistry.Entry.browser(
            Self.lark, .path(folder: "/Applications/Example.app/Contents/MacOS", name: "example-web")
        )
        var pair = try Self.pair(.agent(Self.kite))
        #expect(throws: AgentsAndBrowsersRefusal.sharedProgramName) { try pair.use(agents: Self.next(2, agent, web)) }
        #expect(pair.agents.inUse?.file.sequence == 1)
        #expect(pair.browsers.isEmpty)
        #expect(try Self.pair(agent, web).refusal == .sharedProgramName)
    }

    @Test func `a registry may turn its own browser into an agent, and its agent into a browser`() throws {
        var pair = try Self.pair(.agent(Self.kite), .browser(Self.lark))
        #expect(pair.browsers == [Self.larkBrowser])
        #expect(pair.refusal == nil)

        try pair.use(agents: Self.next(2, .agent(Self.lark), .browser(Self.kite)))
        #expect(pair.agents.inUse?.file.sequence == 2)
        #expect(pair.browsers == [Self.kiteBrowser])
    }

    /// A list from elsewhere is not the registry's to change, nor the other way round.
    @Test func `a new registry leaves the list from elsewhere, and a new list the registry's own`() throws {
        var pair = try Self.pair(.browser(Self.lark), elsewhere: [Self.other])
        #expect(pair.browsers == [Self.larkBrowser, Self.other])

        try pair.use(browsers: [])
        #expect(pair.browsers == [Self.larkBrowser])
        try pair.use(browsers: [Self.other])
        try pair.use(agents: Self.next(2, .agent(Self.lark), .browser(Self.kite)))
        #expect(pair.browsers == [Self.kiteBrowser, Self.other])

        #expect(throws: AgentsAndBrowsersRefusal.sharedSignature) { try pair.use(browsers: [Self.larkBrowser]) }
        #expect(pair.browsers == [Self.kiteBrowser, Self.other])
    }
}
