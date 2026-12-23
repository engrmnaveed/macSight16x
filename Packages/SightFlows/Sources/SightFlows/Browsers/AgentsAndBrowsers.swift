// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// The agent registry and the signatures of listed browsers that are in use together, so that no program is taken for
/// an agent by the one and for a browser by the other (actors-and-agents §3).
///
/// A new file of either is asked about here before it is used, against the other as it is in use. If the two would
/// name one program, what is new is refused whole and the earlier pair stays: what is cleared for a browser cannot be
/// brought back. Whether a file may be used at all, by its digest, its signature and its sequence, is the chooser's to
/// say (`DataFileChooser`).
///
/// The bundles macOS lists as able to open web links are no part of it. They come from no file that could be refused,
/// and any app can put itself among them.
public struct AgentsAndBrowsers: Sendable {
    /// The most signatures a list may hold: as many as a registry could hold rules.
    public static let browserLimit = RegistryLimits.entries * RegistryLimits.rules

    /// The longest text of a listed signature, in UTF-8 bytes: that of a registry's strings.
    public static let textLimit = RegistryLimits.stringBytes

    /// The choice of agent registry in use. The newest registry used, which the chooser needs for the next choice, is
    /// the one in its record of files used. What that record says of other kinds of file may be out of date.
    public private(set) var agents: DataFileChoice<AgentRegistry>

    /// The signatures of listed browsers in use.
    public private(set) var browsers: [BrowserSignature]

    /// Starts from what is bundled with the app, whatever it holds. A test keeps the bundled files from naming one
    /// program; if they do all the same, both are used, since to know no agent or no browser would be worse.
    public init(bundledAgents: DataFileChoice<AgentRegistry>, bundledBrowsers: [BrowserSignature]) {
        self.init(agents: bundledAgents, browsers: bundledBrowsers)
    }

    private init(agents: DataFileChoice<AgentRegistry>, browsers: [BrowserSignature]) {
        self.agents = agents
        self.browsers = browsers
    }

    /// Why the two would not be used together, or `nil`. A pair in use has a refusal only if the bundled one had it.
    ///
    /// Only entries that start sessions are asked about: the registry is where a browser is listed too. Texts are
    /// compared by their bytes. It reads each list once, so it costs what the two hold.
    public var refusal: AgentsAndBrowsersRefusal? {
        guard browsers.count <= Self.browserLimit else { return .tooManyBrowsers }
        guard browsers.allSatisfy(Self.isShortEnough) else { return .browserTextTooLong }
        let listed = ListedPrograms(browsers)
        for entry in agents.inUse?.file.entries ?? [] where entry.isSessionRoot {
            for rule in entry.rules {
                if let refusal = listed.refusal(of: rule) {
                    return refusal
                }
            }
        }
        return nil
    }

    /// Uses a new registry, a new list, or both, or refuses what is new and changes nothing. Two that come together
    /// are given together: a program may leave one for the other, and either alone would then be refused.
    ///
    /// The choice that stays is the whole earlier one, a refreshed copy included, with its record of files used, so a
    /// file refused here is never recorded as used.
    public mutating func use(
        agents: DataFileChoice<AgentRegistry>? = nil,
        browsers: [BrowserSignature]? = nil
    ) throws(AgentsAndBrowsersRefusal) {
        let offered = AgentsAndBrowsers(agents: agents ?? self.agents, browsers: browsers ?? self.browsers)
        if let refusal = offered.refusal {
            throw refusal
        }
        self = offered
    }

    private static func isShortEnough(_ browser: BrowserSignature) -> Bool {
        [browser.teamIdentifier, browser.signingIdentifier, browser.programName].allSatisfy { text in
            text.map { $0.utf8.count <= textLimit } ?? true
        }
    }
}

extension AgentsAndBrowsers: RedactedPrinting {
    /// A fixed placeholder. Nothing of either is ever printed.
    public static let placeholder = "<agents and browsers>"
}

/// The programs a list of browsers names, by the bytes of what it says of them.
private struct ListedPrograms {
    private struct Signature: Hashable {
        let team: [UInt8]
        let identifier: [UInt8]
    }

    private var signatures: Set<Signature> = []
    private var names: Set<[UInt8]> = []

    init(_ browsers: [BrowserSignature]) {
        for browser in browsers {
            // One with no team is a part of macOS, which no rule of a registry names.
            if let team = browser.teamIdentifier {
                signatures.insert(Signature(team: Array(team.utf8), identifier: Array(browser.signingIdentifier.utf8)))
            }
            if let name = browser.programName {
                names.insert(Array(name.utf8))
            }
        }
    }

    /// Why an agent may not have this rule, or `nil`.
    func refusal(of rule: RegistryRule) -> AgentsAndBrowsersRefusal? {
        switch rule {
        case let .codeSignature(team, identifier):
            let signature = Signature(team: Array(team.untrusted.utf8), identifier: Array(identifier.untrusted.utf8))
            return signatures.contains(signature) ? .sharedSignature : nil
        case let .executablePath(_, name):
            return names.contains(Array(name.untrusted.utf8)) ? .sharedProgramName : nil
        }
    }
}
