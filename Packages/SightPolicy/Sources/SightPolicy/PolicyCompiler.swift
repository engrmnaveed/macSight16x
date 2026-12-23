// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// Turns the person's policy into the decision table the filter reads, with the knowledge base, the registry, the
/// public suffix list, the sessions the app knows and what each actor has already reached (policy-engine §8).
///
/// It is pure: no I/O and no clock, and the same inputs give the same table, whatever order the policy lists things
/// in. It takes a policy only as an `AdmittedPolicy`, which is within its shares of every section of the table, of the
/// string pool and of the 4 MiB (`TableBudget`, `TablePoolBudget`), so the table has room for every pause beside any
/// data file its reader accepts. An entry that lets flows through on a public suffix, which a newer suffix list can
/// make of one saved before, is left out and never refused (`entriesOnPublicSuffixes(in:)` lists it). What the app
/// observed, the sessions and the history, never makes it refuse either: what does not fit is left out, and a chain out
/// of its form is held as not complete (`ObservedFit`, `SessionName`).
///
/// What is left to refuse is a fault, of the compiler or of a knowledge base no reader accepted (`CompileRefusal`,
/// policy-engine §8.3). The app then puts the current pauses into the last table compiled for a stored policy
/// (`DecisionTable.replacingPauses(with:generation:)`), so that no refusal costs the filter a pause.
public struct PolicyCompiler: Sendable {
    /// The agent registry: each agent's model hosts, and the scope preset an agent or bot starts with.
    public let registry: AgentRegistry

    /// Which registry file it was read from, as the table's header carries it.
    public let registryIdentity: DataIdentity

    /// The destination knowledge base.
    public let classes: DestinationClasses

    /// The public suffix list: to find a domain that is a public suffix, and a name's registrable domain.
    public let suffixes: PublicSuffixList

    /// Makes a compiler for one registry and one knowledge base that was read, with the digest of the file it was read
    /// from. The public suffix list is the one the knowledge base was read against, so that the table's classes and the
    /// header's "suffix list not known" bit come from one list, never two that could disagree (M3-22).
    ///
    /// Refuses a knowledge base the policy's rules cannot hold whole, never leaving a service or a domain out
    /// (`DestinationClasses.init(knowledgeBase:digest:)`).
    public init(
        registry: AgentRegistry,
        registryIdentity: DataIdentity,
        knowledgeBase: DestinationKnowledgeBase,
        knowledgeBaseDigest: some Collection<UInt8>
    ) throws(CompileRefusal) {
        try self.init(
            registry: registry,
            registryIdentity: registryIdentity,
            classes: DestinationClasses(knowledgeBase: knowledgeBase, digest: knowledgeBaseDigest),
            suffixes: knowledgeBase.suffixes
        )
    }

    /// Makes a compiler for one registry, classes and suffix list. For tests, which make classes by hand and may
    /// pair them with any list.
    init(
        registry: AgentRegistry,
        registryIdentity: DataIdentity,
        classes: DestinationClasses,
        suffixes: PublicSuffixList
    ) {
        self.registry = registry
        self.registryIdentity = registryIdentity
        self.classes = classes
        self.suffixes = suffixes
    }

    /// The decision table for an admitted policy, the sessions the app knows, and what each actor has already reached.
    ///
    /// `generation` is the table's: the app raises it with every table it compiles and sends, whatever changed, and
    /// the filter takes a table only if its generation is higher than that of the one it holds. The compiler never
    /// makes one up, and the policy's own generation is not it.
    public func compile(
        _ policy: AdmittedPolicy,
        generation: UInt64,
        sessions: [FlowSession] = [],
        history: DestinationHistory = .none
    ) throws(CompileRefusal) -> DecisionTable {
        try compile(policy.policy, generation: generation, sessions: sessions, history: history)
    }

    /// The decision table for a policy, admitted or not. For this package only, never public: outside it, only an
    /// admitted policy compiles. Tests compile policies no one could save. One too large is refused by the table's own
    /// caps (`tooManyRecords`, `tooLarge`), never cut to fit.
    func compile(
        _ policy: Policy,
        generation: UInt64,
        sessions: [FlowSession] = [],
        history: DestinationHistory = .none
    ) throws(CompileRefusal) -> DecisionTable {
        try policy.check()
        var builder = try builder(policy)
        let (sessionNames, conflicting) = Self.sessionNames(sessions)
        builder.sessions = sessionNames
        builder.known = known(history, policy: policy)
        builder.usualUpload = usualUpload(history, policy: policy)
        // The policy must fit on its own; the sessions, then the history, take what room is left.
        return try builder.table { kept in
            TableHeader(
                generation: generation,
                knowledgeBase: classes.identity,
                registry: registryIdentity,
                mode: policy.mode,
                settings: policy.settings,
                allAgentsPaused: policy.paused.allAgents,
                suffixListNotKnown: suffixes.refusal != nil,
                knownShed: kept.knownShed,
                usualUploadsShed: kept.usualUploadsShed,
                sessionsShed: kept.sessionsShed || conflicting
            )
        }
    }

    /// Everything but the sessions and history, by name.
    private func builder(_ policy: Policy) throws(CompileRefusal) -> TableBuilder {
        var builder = TableBuilder()
        builder.scopes = policy.scopes.map(scopeName)
        addRegistryDefaults(to: &builder)
        // A rule that passes flows on a public suffix is left out whole, not left with no entry: the decoder refuses a
        // rule on a domain that does not hold that domain.
        for rule in policy.rules where !leavesOut(rule.destination, verdict: rule.verdict) {
            builder.rules.append(RuleName(
                id: rule.id.rawValue,
                subject: SubjectName(rule.subject),
                verdict: rule.verdict,
                target: TableTarget(rule.destination.target),
                entries: entries([rule.destination], verdict: rule.verdict, agent: rule.subject.agent)
            ))
        }
        builder.grants = policy.grants.map(GrantName.init)
        try addClasses(to: &builder)
        builder.paused = Set(policy.paused.actors.map(ActorName.init))
        return builder
    }

    /// Refuses a table the decoder would refuse for what its lists mean: a rule whose entries are not what its
    /// destination names, or an entry that lets flows through on a domain while the suffix list is not known. A
    /// backstop: the compiler makes every rule's entries from its destination, and holds such an entry as a host.
    static func requireConsistent(_ table: DecisionTable) throws(CompileRefusal) {
        let lists = TableDecoding.lists(
            scopes: table.scopes,
            rules: table.rules,
            entries: TableDecoding.Entries(
                names: table.nameEntries,
                addresses: table.addressEntries,
                groups: table.groupEntries
            )
        )
        switch TableDecoding.fault(in: lists, suffixListNotKnown: table.header.suffixListNotKnown) {
        case .ruleNotOfItsTarget: throw .ruleNotOfItsTarget
        case .passingDomainWithSuffixListNotKnown: throw .passingDomainWithSuffixListNotKnown
        case nil: break
        }
    }

    /// The sessions as the table holds them, each chain in its one form (`SessionName`). One session given twice is
    /// held once. A root given with two different sessions is left out, since the table cannot say which is right:
    /// it then counts as bounds not fully known, and `true` says a session was left out.
    private static func sessionNames(_ sessions: [FlowSession]) -> (names: [SessionName], conflicting: Bool) {
        var byRoot: [RootName: Set<SessionName>] = [:]
        for session in sessions {
            byRoot[RootName(session.root), default: []].insert(SessionName(session))
        }
        let names = byRoot.values.compactMap { $0.count == 1 ? $0.first : nil }
        return (names, names.count < byRoot.count)
    }

    private func scopeName(_ scope: Scope) -> ScopeName {
        ScopeName(
            id: scope.id.rawValue,
            owner: ActorName(scope.owner),
            project: scope.project?.rawValue,
            fromRegistry: false,
            onNew: scope.onNew,
            preset: scope.preset,
            lists: ScopeList.allCases.map { list in
                entries(scope.entries(list), verdict: list.verdict, agent: scope.owner.agent)
            }
        )
    }

    /// A default scope from the registry's preset for every agent and bot the policy gives no default scope. Never
    /// for an entry of kind `app`: an app has no scope unless the person gives it one.
    private func addRegistryDefaults(to builder: inout TableBuilder) {
        let withDefault = Set(builder.scopes.filter { $0.project == nil }.map(\.owner))
        for entry in registry.entries where entry.kind != .app {
            let owner = ActorName(agent: entry.key)
            guard !withDefault.contains(owner) else { continue }
            let preset = Preset.named(PresetKey(entry.defaultScope))
            builder.scopes.append(ScopeName(
                id: UUIDWords.zero,
                owner: owner,
                project: nil,
                fromRegistry: true,
                onNew: preset.onNew,
                preset: preset.key,
                lists: [[], [], entries(preset.mayReach, verdict: ScopeList.mayReach.verdict, agent: entry.key)]
            ))
        }
    }

    /// The knowledge base's services and the class of each of their domains and blocks, refusing a domain that is a
    /// public suffix under either section of the list, and a shared domain that is one under the ICANN section.
    private func addClasses(to builder: inout TableBuilder) throws(CompileRefusal) {
        for service in classes.services {
            for domain in service.domains
                where suffixes.registrableDomain(of: domain.host, in: .icannAndPrivate) == .none
            {
                throw .domainIsPublicSuffix
            }
            for domain in service.sharedDomains where suffixes.registrableDomain(of: domain.host, in: .icann) == .none {
                throw .sharedDomainIsPublicSuffix
            }
            let key = TableString(kind: .serviceKey, text: service.key.rawValue)
            builder.services.append(ServiceName(
                key: key,
                category: TableString(kind: .categoryKey, text: service.category.rawValue),
                scoring: service.scoring.rawValue,
                ports: service.ports
            ))
            builder.classes += service.domains.map {
                ClassName(pattern: .name(TableString(name: $0.host), shared: false), service: key)
            }
            builder.classes += service.sharedDomains.map {
                ClassName(pattern: .name(TableString(name: $0.host), shared: true), service: key)
            }
            builder.classes += service.blocks.map { ClassName(pattern: .block(TableBlock($0)), service: key) }
        }
    }

    /// The entries one list or rule compiles to. A category, a service and anywhere stay one entry each; the agent's
    /// own model provider becomes its registry hosts; connected services become nothing yet; and an entry that lets
    /// flows through on a public suffix is left out (`domainKind(_:verdict:)`). While the suffix list is not known, a
    /// domain entry and a category or service entry say that a name under their domains matches them only unconfirmed
    /// (bit 4, policy-engine §8.2).
    private func entries(_ list: [ScopeEntry], verdict: Verdict, agent: AgentKey?) -> [EntryName] {
        let listNotKnown = suffixes.refusal != nil
        var compiled: [EntryName] = []
        for entry in list {
            let terms = TableEntryTerms(
                verdict: verdict,
                direction: entry.direction,
                ports: entry.ports,
                underDomainUnconfirmed: false
            )
            let targets: [EntryName.Target] = switch EntryForm(entry.target) {
            case let .domain(name):
                domainKind(name, verdict: verdict).map { [.name(TableString(name: name.host), $0)] } ?? []
            case let .host(name): [.name(TableString(name: name.host), .host)]
            case let .other(target): [target]
            case .modelProvider: (agent.map(modelHosts) ?? []).map { .name(TableString(name: $0.host), .host) }
            case .nothing: []
            }
            compiled += targets.map { target in
                let underDomain = switch target {
                case let .name(_, kind): listNotKnown && kind == .domain
                case .block: false
                case let .group(kind, _): listNotKnown && kind != .anywhere
                }
                return EntryName(target: target, terms: terms.withUnderDomainUnconfirmed(underDomain))
            }
        }
        return compiled
    }

    /// The hosts of an agent's model provider, from its registry entry. Each passed the written form of the host
    /// name rule when the registry was read (actors-and-agents §3), so none is dropped here.
    private func modelHosts(_ agent: AgentKey) -> [DomainName] {
        let key = Array(agent.rawValue.utf8)
        let entry = registry.entries.first { Array($0.key.rawValue.utf8) == key }
        return entry?.modelHosts.compactMap { try? DomainName($0.untrusted) } ?? []
    }
}

// MARK: History

extension PolicyCompiler {
    /// The actors whose flows can be scored, so whose history the table holds (policy-engine §4, §8.2): agents and
    /// bots, macOS, and any actor the person gave a scope. An app with no scope passes without a score, so what it
    /// reached is never read and is not kept.
    private static func scored(_ policy: Policy) -> (ActorRef) -> Bool {
        let withScope = Set(policy.scopes.map { ActorName($0.owner) })
        return { actor in
            switch actor.kind {
            case .agent, .system: true
            case .app: withScope.contains(ActorName(actor))
            }
        }
    }

    /// What each scored actor and this Mac have already reached, as the table holds it: services, registrable
    /// domains and addresses, and an exact host for a name with no registrable domain, for one whose registrable
    /// domain has a public suffix beneath it, and for any name while the suffix list is not known.
    private func known(_ history: DestinationHistory, policy: Policy) -> Set<KnownName> {
        let isScored = Self.scored(policy)
        var known: Set<KnownName> = []
        for (actor, destinations) in history.byActor where isScored(actor) {
            let name = ActorName(actor)
            known.formUnion(destinations.map { KnownName(actor: name, destination: destination($0)) })
        }
        known.formUnion(history.onThisMac.map { KnownName(actor: nil, destination: destination($0)) })
        return known
    }

    /// The usual upload of each scored actor.
    private func usualUpload(_ history: DestinationHistory, policy: Policy) -> [ActorName: UInt64] {
        let isScored = Self.scored(policy)
        var uploads: [ActorName: UInt64] = [:]
        for (actor, bytes) in history.usualUpload where isScored(actor) {
            uploads[ActorName(actor)] = bytes
        }
        return uploads
    }

    /// One destination as the table keeps it: a name as its registrable domain under both sections of the suffix
    /// list, so that a customer's name under a hosting suffix (`example.github.io`) is its own. A registrable domain
    /// with a public suffix beneath it (`amazonaws.com`, above `s3.amazonaws.com`) is not kept as a record, since that
    /// would cover every name under the suffix, which are other customers': the exact host is kept instead, and
    /// nothing walks up from an exact host (policy-engine §8.2).
    private func destination(_ known: KnownDestination) -> KnownName.Destination {
        switch known {
        case let .service(key): .service(TableString(kind: .serviceKey, text: key.rawValue))
        case let .name(name):
            switch suffixes.registrableDomain(of: name, in: .icannAndPrivate) {
            case let .domain(domain):
                switch suffixes.publicSuffix(beneath: domain) {
                case .absent: .registrableDomain(TableString(name: domain))
                case .present, .notKnown: .host(TableString(name: name))
                }
            case .none, .notKnown: .host(TableString(name: name))
            }
        case let .address(address): .address(PolicyAddress(address))
        }
    }
}
