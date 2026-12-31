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
/// The registry lists browsers itself (`../decisions.md` #98). Those are read out of it here, so they come and go with
/// it, and only signatures listed anywhere else are passed in.
///
/// The person's default browser and the apps they added are no part of it: they come from no file that could be
/// refused.
public struct AgentsAndBrowsers: Sendable {
    /// The most signatures that may be passed in: as many as a registry could hold rules. A registry's own are bounded
    /// by its reader.
    public static let browserLimit = RegistryLimits.entries * RegistryLimits.rules

    /// The longest text of a listed signature, in UTF-8 bytes: that of a registry's strings.
    public static let textLimit = RegistryLimits.stringBytes

    /// The choice of agent registry in use. The newest registry used, which the chooser needs for the next choice, is
    /// the one in its record of files used. What that record says of other kinds of file may be out of date.
    public private(set) var agents: DataFileChoice<AgentRegistry>

    /// The signatures listed anywhere but in the registry in use.
    private var elsewhere: [BrowserSignature]

    var hasCatalog: Bool {
        !elsewhere.isEmpty
    }

    /// The signatures of listed browsers in use: those the registry in use lists itself, then those listed elsewhere.
    /// One that both list is there twice.
    public var browsers: [BrowserSignature] {
        (agents.inUse?.file.listedBrowsers ?? []) + elsewhere
    }

    /// What recognizes the agents of the registry in use. Whoever recognizes agents beside a list of browsers takes it
    /// from here: a choice of registry has one too (`DataFileChoice.matcher`), but of a file that nobody asked about.
    public var checkedMatcher: AgentMatcher {
        agents.matcher
    }

    /// Starts from what is bundled with the app, whatever it holds: the registry, and the browsers listed anywhere but
    /// in it. A test keeps the bundled files from naming one program; if they do all the same, both are used, since to
    /// know no agent or no browser would be worse.
    ///
    /// The registry's bytes, the build's entry for them and the newest files used go to the chooser from here, with no
    /// refreshed copy. A refreshed one comes in only by `use`, so none is ever in use that was not asked about.
    public init(
        bundledBytes: [UInt8],
        compiledDigest: CompiledDigest = CompiledDigests.agents,
        accepted: AcceptedDataFiles,
        bundledBrowsers: [BrowserSignature]
    ) {
        agents = DataFileChooser.choose(
            AgentRegistry.self,
            bundledBytes: bundledBytes,
            compiledDigest: compiledDigest,
            refreshed: nil,
            accepted: accepted
        )
        elsewhere = bundledBrowsers
    }

    private init(agents: DataFileChoice<AgentRegistry>, elsewhere: [BrowserSignature]) {
        self.agents = agents
        self.elsewhere = elsewhere
    }

    /// Why the two would not be used together, or `nil`. A pair in use has a refusal only if the bundled one had it.
    ///
    /// Entries that start sessions are asked about beside every listed browser, the registry's own among them: its
    /// reader keeps two entries from having one signature, but not from having programs of one name. Texts are compared
    /// by their bytes. It reads each list once, so it costs what the two hold.
    public var refusal: AgentsAndBrowsersRefusal? {
        guard elsewhere.count <= Self.browserLimit else { return .tooManyBrowsers }
        guard elsewhere.allSatisfy(Self.isShortEnough) else { return .browserTextTooLong }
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

    /// Uses a new registry, a new list from elsewhere, or both, or refuses what is new and changes nothing. A registry
    /// brings the browsers it lists itself, and they are not passed in. Two that come together are given together: a
    /// program may leave one for the other, and either alone would then be refused.
    ///
    /// The choice that stays is the whole earlier one, a refreshed copy included, with its record of files used, so a
    /// file refused here is never recorded as used.
    ///
    /// Once a refreshed registry is in use, only another refreshed one takes its place. The chooser answers a file it
    /// refuses with the bundled copy, and with that the browsers only the refreshed one lists would be gone.
    ///
    /// A choice made from an older record of files used than the pair's is refused. The chooser holds a file to the
    /// record it is given, so of two files chosen before either was used, the older could else follow the newer.
    public mutating func use(
        agents: DataFileChoice<AgentRegistry>? = nil,
        browsers: [BrowserSignature]? = nil
    ) throws(AgentsAndBrowsersRefusal) {
        if let agents {
            if self.agents.outcome.copyInUse == .refreshed, agents.outcome.copyInUse != .refreshed {
                throw .notRefreshed
            }
            guard Self.keepsPace(agents.accepted[.agents], with: self.agents.accepted[.agents]) else {
                throw .olderRecord
            }
        }
        let offered = AgentsAndBrowsers(agents: agents ?? self.agents, elsewhere: browsers ?? elsewhere)
        if let refusal = offered.refusal {
            throw refusal
        }
        self = offered
    }

    /// Whether the newest registry of a choice's record is the newest used, or newer. It asks what the chooser asks of
    /// a refreshed file: not an older one, and not another file with the same sequence.
    private static func keepsPace(_ newest: RegistryIdentity?, with used: RegistryIdentity?) -> Bool {
        guard let used else { return true }
        return newest == used || newest.map { $0.sequence > used.sequence } ?? false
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
