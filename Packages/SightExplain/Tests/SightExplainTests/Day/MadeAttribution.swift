// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows

extension MadeDay.Maker {
    static let browserPath = "/Applications/Example Browser.app"
    static let mailPath = "/Applications/Example Mail.app"
    static let webHelperPath = "/Library/Example/web-helper"

    /// The browsers of these days: one by its bundle, and the program that does the networking of web views by its
    /// signature.
    static let browsers = BrowserList(
        bundlePaths: [ObservedString(browserPath)],
        signatures: [BrowserSignature(
            teamIdentifier: nil, signingIdentifier: "com.example.web-helper", programName: "web-helper", kind: .webViews
        )]
    )

    /// Where the program is that connects.
    var path: String {
        switch self {
        case let .program(number): "/opt/example/bin/tool-\(number)"
        case .browser: Self.browserPath + "/Contents/MacOS/Example Browser"
        case .mail(webView: false): Self.mailPath + "/Contents/MacOS/Example Mail"
        case .mail(webView: true): Self.webHelperPath
        case let .app(_, path, _): path
        case .agent, .browsersAgent: "/opt/example/bin/example-agent"
        }
    }

    /// Who signed it, which is known of the web views' program, and of the agent's: where a session of a program with
    /// no signature connects is never stored.
    var signing: FlowFact<SigningIdentity> {
        let (identifier, team): (String, String?)
        switch self {
        case let .app(_, _, signing): return signing
        case .mail(webView: true), .browsersAgent: (identifier, team) = ("com.example.web-helper", nil)
        case .agent: (identifier, team) = ("com.example.agent", "EXAMPLETEAM")
        case .program, .browser, .mail(webView: false): return .unknown(.notReported)
        }
        return .known(SigningIdentity(
            signingIdentifier: ObservedString(identifier),
            teamIdentifier: team.map { ObservedString($0) },
            isPlatformBinary: team == nil,
            isAdHoc: false,
            validity: .anchoredToApple
        ))
    }

    /// The session it is of, if it is an agent's.
    fileprivate var session: SessionRoot? {
        switch self {
        case let .agent(root), let .browsersAgent(root): root
        case .program, .browser, .mail, .app: nil
        }
    }

    fileprivate var actor: FlowActor {
        switch self {
        case .program: FlowActor(of: .program(path: ObservedString(path)), sessionKind: nil)
        case .browser: FlowActor(of: .app(bundlePath: ObservedString(Self.browserPath)), sessionKind: nil)
        case .mail: FlowActor(of: .app(bundlePath: ObservedString(Self.mailPath)), sessionKind: nil)
        case let .app(bundle, _, _): FlowActor(of: .app(bundlePath: ObservedString(bundle)), sessionKind: nil)
        case let .agent(root), let .browsersAgent(root):
            FlowActor(of: .session(root), sessionKind: .agent, registryName: ObservedString("Stored Agent"))
        }
    }
}

extension FlowAttribution {
    /// The process of every made connection: nothing here tells one from another by it.
    static let process = ProcessKey(pid: 4242, startMicroseconds: 1_796_770_000_000_000)

    static func made(
        _ maker: MadeDay.Maker,
        account: FlowFact<FlowAccount> = .known(.person),
        strength: AttributionStrength = .observed,
        joinFlags: JoinFlags = [],
        isRuleKnown: Bool = true
    ) throws -> FlowAttribution {
        let path = FlowFact.known(ObservedString(maker.path))
        return try FlowAttribution(
            process: FlowProcess(
                key: process,
                path: path,
                name: .known(ObservedString("example")),
                signing: maker.signing,
                parent: .unknown(.notReported),
                account: account
            ),
            actor: maker.actor,
            rootProgram: maker.session.map {
                FlowRootProgram(session: $0, path: path, signing: maker.signing, isRuleKnown: isRuleKnown)
            },
            strength: strength,
            chainComplete: maker.session.map { _ in true },
            rootRunning: maker.session.map { _ in .known(true) },
            joinFlags: joinFlags,
            tool: .subjectItself
        )
    }
}
