// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightFlows
import SightNet

/// What gives the actors and the places of a stored day their names: the registry, the browsers and the services.
///
/// The store keeps who and where as evidence, an actor's key and an address, and never a name that a data file gives.
/// So names are given as a day is read, by what is known then, and a day that was told by other names is told again
/// from its start (`StoredDays.change(to:)`).
public struct DayNames: Sendable {
    /// The programs that may be called a browser. They must be those the pipeline goes by.
    let browsers: BrowserList

    /// The services a host name tied to an address leads to, or `nil` where no source of the day has names.
    let services: DestinationKnowledgeBase?

    /// The whole registry, including the apps whose signatures `apps` looks up.
    private let entries: [AgentKey: RegistryEntry]
    let apps: AgentMatcher.Apps

    /// Give `agents` every entry of the registry in use, apps included. The browsers are those the pipeline goes by,
    /// and only a source that has names needs the services.
    public init(
        agents: some Sequence<RegistryEntry>,
        browsers: BrowserList,
        services: DestinationKnowledgeBase? = nil
    ) {
        entries = Dictionary(agents.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        apps = AgentMatcher.Apps(entries.values)
        self.browsers = browsers
        self.services = services
    }

    /// Whether a bot is among the agents and bots of the registry.
    var recognizesBots: Bool {
        entries.values.contains { $0.kind == .bot }
    }

    /// Whether nobody is, as where no registry file could be used (`AgentMatcher.empty`).
    var recognizesNone: Bool {
        entries.isEmpty
    }

    /// The reserved names for this day's sentence context. A registry update can remove an app or rename it.
    /// Keep the bundled names and vendors reserved too, without granting any of their signature rules.
    public func reservedNames(bundled: AgentRegistry?) -> ReservedNames {
        ReservedNames(entries: Set(entries.values).union(bundled?.entries ?? []))
    }

    /// The registry's entry for a stored agent or bot, or `nil` for any other actor, and for one the registry in use
    /// does not list. Keys are the same only byte for byte, as the store has them.
    func entry(of actor: ActorKey) -> RegistryEntry? {
        guard actor.kind == .registryAgent, let text = String(validating: actor.payload, as: UTF8.self),
              let entry = entries[AgentKey(rawValue: text)], entry.kind != .app,
              entry.key.rawValue.utf8.elementsEqual(actor.payload)
        else { return nil }
        return entry
    }

    /// The signature belongs to the program that connected. The resolver can name an app above it instead. In that
    /// case the store has no signature for the app. The bundle only ties the evidence to the actor, byte for byte.
    func app(_ actor: FlowActor, process: FlowProcess?) -> RegistryEntry? {
        guard actor.kind == .app, let process, let app = apps.recognize(process.signing.reading),
              let path = process.path.value, let bundle = OwnProgram.bundle(ofProgramAt: path),
              actor.key == ActorKey(of: .app(bundlePath: bundle)) else { return nil }
        return app
    }

    /// Whether a day told by the other names is told by these as well. Services cannot be compared, so with any the
    /// answer is no.
    func givesTheSame(as other: DayNames) -> Bool {
        services == nil && other.services == nil && entries == other.entries && browsers == other.browsers
    }
}

extension DayNames: PlaceholderPrinting {
    /// A fixed placeholder. The names and the paths are never printed.
    public static let placeholder = "<day names>"
}
