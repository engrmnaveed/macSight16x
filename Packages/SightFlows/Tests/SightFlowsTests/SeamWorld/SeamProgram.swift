// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows

/// A program of a world that has a real session seam, with the plain truth about it: when it is an agent, and when it
/// is a browser. No rule of the packages is asked for either. Every path, team and identifier is invented.
enum SeamProgram: CaseIterable {
    /// No agent and no browser.
    case shell, tool
    /// The default browser.
    case browser
    /// A program that somebody put into that app and that somebody else signed: no browser. The person may say that it
    /// is an agent.
    case planted
    /// A program outside that app, whose signature the registry lists as a browser's.
    case webHelper
    /// An app the person adds in the longer list, and a browser of the second registry by its signature.
    case app
    /// No browser. The person may say that it is an agent.
    case plain
    /// An agent of the registry, known by its signature.
    case signedAgent
    /// An agent of the registry, known by its place alone.
    case placedAgent
    /// A program at that same place, whose signature is a browser's that is listed beside the registry.
    case placedBrowser
    /// An agent of the second registry only, known by its signature.
    case laterAgent

    var path: String {
        switch self {
        case .shell: "/bin/zsh"
        case .tool: "/usr/bin/curl"
        case .browser: "/Applications/Example Browser.app/Contents/MacOS/Example Browser"
        case .planted: "/Applications/Example Browser.app/Contents/Helpers/planted"
        case .webHelper: "/Library/Example/web-helper"
        case .app: "/Applications/Example.app/Contents/MacOS/Example"
        case .plain: "/opt/example/bin/plain"
        case .signedAgent: "/opt/example/bin/example-agent"
        case .placedAgent, .placedBrowser: "/opt/example/tools/path-agent"
        case .laterAgent: "/opt/example/bin/later-agent"
        }
    }

    /// The team and the identifier that sign it; `nil` for a program of macOS.
    private var signer: (team: String, identifier: String)? {
        switch self {
        case .shell, .tool: nil
        case .browser: ("EXAMPLEWEB", "com.example.browser")
        case .planted: ("EXAMPLETM6", "com.example.planted")
        case .webHelper: ("EXAMPLEWEB", "com.example.web-helper")
        case .app: ("EXAMPLETM4", "com.example.app")
        case .plain: ("EXAMPLETM5", "com.example.plain")
        case .signedAgent: ("EXAMPLETM1", "com.example.agent")
        case .placedAgent: ("EXAMPLETM2", "com.example.placed")
        case .placedBrowser: ("EXAMPLEWEB", "com.example.web-engine")
        case .laterAgent: ("EXAMPLETM3", "com.example.later")
        }
    }

    var signing: SigningIdentity {
        MadeProcess.signature(
            signer?.identifier ?? "com.example.platform", team: signer?.team, isPlatformBinary: signer == nil
        )
    }

    /// The signature the person's answer about it is kept by.
    var asked: ProgramSignature? {
        signer.flatMap { ProgramSignature(storedTeam: $0.team, storedIdentifier: $0.identifier) }
    }

    /// Those the person may say are agents.
    static let mayBeTold: [SeamProgram] = [.browser, .planted, .webHelper, .app, .plain]

    /// The key its sessions have, by the registry's file or by the person's answer.
    var agentKey: AgentKey? {
        switch self {
        case .shell, .tool: nil
        case .signedAgent: AgentKey(rawValue: "example-0")
        case .placedAgent, .placedBrowser: AgentKey(rawValue: "example-1")
        case .laterAgent: AgentKey(rawValue: "example-3")
        case .browser, .planted, .webHelper, .app, .plain: asked.map { AgentKey(toldFor: $0) }
        }
    }

    // MARK: - The truth

    /// The agent it is, when it is one: two programs at one place are the same agent, which is known by that place.
    var agent: SeamProgram {
        self == .placedBrowser ? .placedAgent : self
    }

    /// Whether it starts sessions, once its signature was read or before that.
    func isAgent(isSigned: Bool, _ known: SeamKnowledge) -> Bool {
        switch self {
        case .shell, .tool: false
        case .placedAgent, .placedBrowser: true
        case .signedAgent: isSigned
        case .laterAgent: isSigned && known.isSecondRegistry
        case .browser, .planted, .webHelper, .app, .plain: isSigned && known.told.contains(self)
        }
    }

    /// Whether a session that it started is a browser's by a list. Those the person may say are agents are agents only
    /// by their word, so the apps on the list count for them.
    func isBrowser(by list: SeamList) -> Bool {
        switch self {
        case .browser, .webHelper, .placedBrowser: true
        case .app: list.hasAddedApp || list.isSecondRegistry
        case .shell, .tool, .planted, .plain, .signedAgent, .placedAgent, .laterAgent: false
        }
    }
}

/// What recognizes the agents at some moment.
struct SeamKnowledge: Equatable {
    var isSecondRegistry = false
    /// The programs the person said are agents.
    var told = Set(SeamProgram.mayBeTold)

    func recognizer() throws -> ToldRecognizer {
        let answers = told.compactMap(\.asked).map { ($0, PersonsAnswer.agent) }
        return try ToldRecognizer(
            SeamList.pair(isSecond: isSecondRegistry).checkedMatcher, answers: Dictionary(uniqueKeysWithValues: answers)
        )
    }
}

/// A list of browsers that may be in use: the default browser, whether the person added an app, and which registry it
/// is of.
struct SeamList: Hashable {
    var hasAddedApp = false
    var isSecondRegistry = false

    static let all = [false, true].flatMap { added in
        [false, true].map { SeamList(hasAddedApp: added, isSecondRegistry: $0) }
    }

    /// The registry's files: the second knows one agent and one browser more.
    static func pair(isSecond: Bool) throws -> AgentsAndBrowsers {
        var entries: [MadeRegistry.Entry] = [
            .agent(.signature(team: "EXAMPLETM1", identifier: "com.example.agent")),
            .agent(.path(folder: "/opt/example/tools", name: "path-agent")),
            .browser(.signature(team: "EXAMPLEWEB", identifier: "com.example.web-helper")),
        ]
        if isSecond {
            entries += [
                .agent(.signature(team: "EXAMPLETM3", identifier: "com.example.later")),
                .browser(.signature(team: "EXAMPLETM4", identifier: "com.example.app")),
            ]
        }
        return try AgentsAndBrowsers(
            bundledAgents: MadeRegistry(sequence: isSecond ? 2 : 1, entries),
            bundledBrowsers: [listed("EXAMPLEWEB", "com.example.web-engine")]
        )
    }

    func browsers() throws -> BrowserList {
        try BrowserList(
            own: [],
            defaultBrowser: Self.app("/Applications/Example Browser.app", .browser),
            added: hasAddedApp ? Self.app("/Applications/Example.app", nil) : [],
            signaturesOf: Self.pair(isSecond: isSecondRegistry)
        )
    }

    /// An app with the signature of its own program, or one that is known by its place alone.
    private static func app(_ place: String, _ program: SeamProgram?) -> [BrowserApp] {
        let signature = (program?.asked).map { asked in
            BrowserSignature(
                teamIdentifier: asked.team.untrusted, signingIdentifier: asked.signingIdentifier.untrusted,
                programName: "Example Browser"
            )
        }
        return [BrowserApp(storedPlace: place, name: ObservedString("Example"), signature: signature)]
            .compactMap(\.self)
    }

    /// What names everything that either names: the second registry's file has all of the first's.
    func with(_ other: SeamList) -> SeamList {
        SeamList(
            hasAddedApp: hasAddedApp || other.hasAddedApp,
            isSecondRegistry: isSecondRegistry || other.isSecondRegistry
        )
    }
}
