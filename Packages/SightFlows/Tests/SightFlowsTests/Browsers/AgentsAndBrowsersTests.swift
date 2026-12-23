// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
@testable import SightFlows
import Testing

/// Which programs an agent registry and a list of browsers may not both name.
@Suite("The registry's agents and the listed browsers")
struct AgentsAndBrowsersTests {
    /// One entry that starts sessions and one listed browser, and whether they name one program.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let rule: MadeRegistry.Rule
        let browser: BrowserSignature
        let refusal: AgentsAndBrowsersRefusal?

        init(
            _ name: String,
            _ rule: MadeRegistry.Rule,
            _ browser: BrowserSignature,
            _ refusal: AgentsAndBrowsersRefusal? = nil
        ) {
            testDescription = name
            self.rule = rule
            self.browser = browser
            self.refusal = refusal
        }
    }

    static let agent = MadeRegistry.Rule.signature(team: "EXAMPLETM1", identifier: "com.example.Kite")
    static let agentPath = MadeRegistry.Rule.path(folder: "/opt/example/bin", name: "example-kite")

    static let signatures: [Case] = [
        Case("the same team and identifier", agent, listed("EXAMPLETM1", "com.example.Kite"), .sharedSignature),
        Case("and a name", agent, listed("EXAMPLETM1", "com.example.Kite", "other"), .sharedSignature),
        Case("another team", agent, listed("EXAMPLETM2", "com.example.Kite")),
        Case("another identifier", agent, listed("EXAMPLETM1", "com.example.Kites")),
        Case("the start of the identifier", agent, listed("EXAMPLETM1", "com.example.Kit")),
        Case("the identifier in other letters", agent, listed("EXAMPLETM1", "com.example.kite")),
        Case("the team in other letters", agent, listed("exampletm1", "com.example.Kite")),
        Case("the Kelvin sign for the letter", agent, listed("EXAMPLETM1", "com.example.\u{212A}ite")),
        Case("the same letters cut elsewhere", agent, listed("EXAMPLETM1c", "om.example.Kite")),
        Case("a part of macOS with the identifier", agent, listed(nil, "com.example.Kite")),
        Case("a name that is the identifier", agent, listed("EXAMPLETM2", "com.example.web", "com.example.Kite")),
    ]

    /// A listed browser whose program has this file name, or none that was read.
    static func web(_ name: String?) -> BrowserSignature {
        listed("EXAMPLETM2", "com.example.web", name)
    }

    static let names: [Case] = [
        Case("the same file name", agentPath, web("example-kite"), .sharedProgramName),
        Case("of a part of macOS", agentPath, listed(nil, "com.example.web", "example-kite"), .sharedProgramName),
        Case("another file name", agentPath, web("example-kites")),
        Case("the end of the file name", agentPath, web("kite")),
        Case("the file name in other letters", agentPath, web("Example-Kite")),
        Case("the folder's name", agentPath, web("bin")),
        Case("the whole path", agentPath, web("/opt/example/bin/example-kite")),
        Case("no name read", agentPath, web(nil)),
        Case("an identifier that is the file name", agentPath, listed("EXAMPLETM2", "example-kite")),
    ]

    @Test(arguments: signatures + names)
    func `an agent's rule and a listed browser name one program only byte for byte`(_ test: Case) throws {
        let registry = MadeRegistry([.agent(test.rule)])
        let pair = try AgentsAndBrowsers(bundledAgents: registry.bundled(), bundledBrowsers: [test.browser])

        #expect(pair.refusal == test.refusal)
    }

    /// The registry is what lists a browser by its signature, so the two share it as a matter of course.
    @Test(arguments: [
        MadeRegistry.Entry.browser(agent, agentPath),
        MadeRegistry.Entry(kind: .app, surface: .desktop, startsSessions: false, rules: [agent, agentPath]),
        MadeRegistry.Entry(kind: .agent, startsSessions: false, rules: [agent, agentPath]),
        MadeRegistry.Entry(kind: .bot, startsSessions: false, rules: [agent, agentPath]),
    ])
    func `an entry that starts no session may be a listed browser`(_ entry: MadeRegistry.Entry) throws {
        let browsers = [listed("EXAMPLETM1", "com.example.Kite", "example-kite")]
        let pair = try AgentsAndBrowsers(bundledAgents: MadeRegistry([entry]).bundled(), bundledBrowsers: browsers)

        #expect(pair.refusal == nil)
    }

    @Test func `every entry, every rule of it and every listed browser is asked about`() throws {
        let first = MadeRegistry.Entry.agent(.signature(team: "EXAMPLETM3", identifier: "com.example.first"))
        let browsers = [listed("EXAMPLETM4", "com.example.web"), listed("EXAMPLETM1", "com.example.Kite")]
        let entries: [[MadeRegistry.Entry]] = [
            [first, .agent(Self.agent)], [.agent(Self.agent), first], [first, .agent(Self.agentPath, Self.agent)],
            [first, MadeRegistry.Entry(kind: .bot, surface: .service, rules: [Self.agent])],
        ]
        for list in entries {
            for order in [browsers, browsers.reversed()] {
                let pair = try AgentsAndBrowsers(bundledAgents: MadeRegistry(list).bundled(), bundledBrowsers: order)
                #expect(pair.refusal == .sharedSignature)
            }
        }
    }

    @Test func `with no registry in use, or no browser listed, nothing is shared`() throws {
        let browser = listed("EXAMPLETM1", "com.example.Kite", "example-kite")
        #expect(AgentsAndBrowsers(bundledAgents: MadeRegistry.none(), bundledBrowsers: [browser]).refusal == nil)

        let registry = try MadeRegistry([.agent(Self.agent, Self.agentPath)]).bundled()
        #expect(AgentsAndBrowsers(bundledAgents: registry, bundledBrowsers: []).refusal == nil)
    }

    // The limits.

    @Test func `a list may hold as many signatures as a registry could hold rules, and no more`() throws {
        #expect(AgentsAndBrowsers.browserLimit == RegistryLimits.entries * RegistryLimits.rules)
        let registry = try MadeRegistry([.agent(Self.agent)]).bundled()
        let many = (1 ... AgentsAndBrowsers.browserLimit).map { listed("EXAMPLETM2", "com.example.web-\($0)") }

        #expect(AgentsAndBrowsers(bundledAgents: registry, bundledBrowsers: many).refusal == nil)
        let more = many + [listed("EXAMPLETM2", "com.example.web")]
        #expect(AgentsAndBrowsers(bundledAgents: registry, bundledBrowsers: more).refusal == .tooManyBrowsers)
        // One signature written many times is as long a list.
        let same = many + [many[0]]
        #expect(AgentsAndBrowsers(bundledAgents: registry, bundledBrowsers: same).refusal == .tooManyBrowsers)
    }

    @Test func `a text on the list may be as long as a registry's, counted in bytes, and no longer`() throws {
        #expect(AgentsAndBrowsers.textLimit == RegistryLimits.stringBytes)
        let registry = try MadeRegistry([.agent(Self.agent)]).bundled()
        let long = String(repeating: "a", count: AgentsAndBrowsers.textLimit)
        let fits = [listed(long, long, long)]
        #expect(AgentsAndBrowsers(bundledAgents: registry, bundledBrowsers: fits).refusal == nil)

        // As many characters, and one byte more.
        let longer = String(repeating: "a", count: AgentsAndBrowsers.textLimit - 1) + "\u{E9}"
        let tooLong = [
            listed(longer, "a", "a"), listed("a", longer, "a"), listed("a", "a", longer), listed(nil, longer),
        ]
        for browser in tooLong {
            let list = fits + [browser]
            #expect(AgentsAndBrowsers(bundledAgents: registry, bundledBrowsers: list).refusal == .browserTextTooLong)
        }
    }

    @Test func `a pair prints none of what it holds`() throws {
        let registry = try MadeRegistry([.agent(Self.agent, Self.agentPath)]).bundled()
        let pair = AgentsAndBrowsers(bundledAgents: registry, bundledBrowsers: [listed("EXAMPLETM2", "example-web")])
        for form in RedactionTests.printed(pair) {
            #expect(form.contains(AgentsAndBrowsers.placeholder))
            #expect(!form.localizedCaseInsensitiveContains("example"))
        }
    }
}
