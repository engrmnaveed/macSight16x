// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// A life of Sight, as its real session engine has it, with two agents that run already when it starts. One's program
/// comes to be on the list of browsers, and the other's does not. Each has started a tool.
struct ListedLife {
    /// Who listed the agent that turns out to be a browser, and what the longer list knows its program by.
    enum Kind: CaseIterable {
        /// The person added it, and its program is in an app that comes to open web links. The other is a second
        /// session of the same agent, whose program is elsewhere.
        case addedInAnApp
        /// The person added it, and its signature is one that comes to be listed.
        case addedBySignature
        /// The registry has it by that signature.
        case registered
    }

    /// The signature that comes to be listed, and the app. Both are invented.
    private static let signature = ProgramSignature(
        storedTeam: "EXAMPLETM2", storedIdentifier: "com.example.web-agent"
    )!
    private static let app = "/Applications/Example Web.app"

    /// The list before, which holds nothing, and as it comes to be.
    static let list = BrowserList(bundlePaths: [], signatures: [])
    static let longerList = BrowserList(
        bundlePaths: [ObservedString(app)],
        signatures: [BrowserSignature(
            teamIdentifier: "EXAMPLETM2", signingIdentifier: "com.example.web-agent", programName: "web-agent"
        )]
    )

    let seam: SessionSeam<ToldRecognizer>
    /// The processes that connect for the browser's session: of one known by its app only a tool, which is in no app.
    let browsers: [ProcessKey]
    /// The one that connects for the other session.
    let other = ToldLife.tool

    init(_ kind: Kind) throws {
        var browser = ToldLife.Agent(
            root: ToldLife.key(4200, startedAt: -200),
            tool: ToldLife.key(4300, startedAt: -100),
            path: kind == .addedInAnApp ? Self.app + "/Contents/MacOS/agent" : "/opt/example/bin/web-agent"
        )
        if kind != .addedInAnApp {
            browser.signature = Self.signature
        }
        var answers = [ToldLife.signature: PersonsAnswer.agent]
        if kind != .registered {
            answers[browser.signature] = .agent
        }
        seam = try ToldLife.seam(
            of: [ToldLife.Agent(path: "/opt/example/bin/helper"), browser],
            ToldRecognizer(kind == .registered ? Self.registry() : .empty, answers: answers)
        )
        browsers = kind == .addedInAnApp ? [browser.tool] : [browser.tool, browser.root]
    }

    /// A registry with that one agent.
    private static func registry() throws -> AgentMatcher {
        let bytes = Array("""
        {"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":[{"key":"example-web-agent",\
        "name":"Example Web Agent","vendor":"Example Vendor","kind":"agent","surface":"cli","sessionRoot":true,\
        "match":[{"kind":"codeSignature","teamId":"EXAMPLETM2","signingId":"com.example.web-agent"}],\
        "modelHosts":[],"defaultScope":"coding-agent"}]}
        """.utf8)
        return try AgentMatcher(AgentRegistry(decoding: bytes), digest: #require(RegistryDigest.sha256(of: bytes)))
    }
}
