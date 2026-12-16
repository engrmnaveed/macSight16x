// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// Turns the person's policy into the decision table the filter reads, with the knowledge base, the registry, the
/// public suffix list, the sessions the app knows and what each actor has already reached (policy-engine §8).
///
/// It is pure: no I/O and no clock, and the same inputs give the same table, whatever order the policy lists things
/// in. It refuses only what the person's own policy says that the table cannot hold safely, and the knowledge base's
/// own faults (`CompileRefusal`, policy-engine §8.3); the app then keeps the last table it sent. What the app observed,
/// the sessions and the history, never makes it refuse: what does not fit is left out, and a chain out of its form is
/// held as not complete (`ObservedFit`, `SessionName`), so a pause always reaches the filter.
public struct PolicyCompiler: Sendable {
    /// The agent registry: each agent's model hosts, and the scope preset an agent or bot starts with.
    public let registry: AgentRegistry

    /// Which registry file it was read from, as the table's header carries it.
    public let registryIdentity: DataIdentity

    /// The destination knowledge base.
    public let classes: DestinationClasses

    /// The public suffix list: to refuse a domain that is a public suffix, and to find a name's registrable domain.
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

    /// Makes a compiler for one registry, classes and suffix list. For tests, which make classes by hand and so may
    /// pair
    /// them with any list.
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

    /// The decision table for a policy, the sessions the app knows, and what each actor has already reached.
    ///
    /// `generation` is the table's: the app raises it with every table it compiles and sends, whatever changed, and
    /// the filter takes a table only if its generation is higher than that of the one it holds. The compiler never
    /// makes one up, and the policy's own generation is not it.
    public func compile(
        _ policy: Policy,
        generation: UInt64,
        sessions: [FlowSession] = [],
        history: DestinationHistory = .none
    ) throws(CompileRefusal) -> DecisionTable {
        try Self.check(policy)
        var builder = try builder(policy)
        // The policy must fit on its own; the sessions, then the history, take what room is left.
        let base = builder.measure()
        try Self.requireFits(base.count, bytes: base.encodedByteCount)
        let (sessionNames, conflicting) = Self.sessionNames(sessions)
        let kept = ObservedFit.fit(
            base: base,
            sessions: sessionNames,
            known: known(history, policy: policy),
            usualUpload: usualUpload(history, policy: policy)
        )
        builder.sessions = kept.sessions
        builder.known = kept.known
        builder.usualUpload = kept.usualUpload
        let table = builder.build(header: TableHeader(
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
        ))
        // Sessions and history were fitted to the room the measure left, so the table fits; checked again as a
        // backstop.
        try Self.requireFits(table.count, bytes: table.encodedByteCount)
        try Self.requireConsistent(table)
        return table
    }

    /// Everything but the sessions and history, by name.
    private func builder(_ policy: Policy) throws(CompileRefusal) -> TableBuilder {
        var builder = TableBuilder()
        for scope in policy.scopes {
            try builder.scopes.append(scopeName(scope))
        }
        try addRegistryDefaults(to: &builder)
        for rule in policy.rules {
            try builder.rules.append(RuleName(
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

    /// Refuses a table past a section's cap or past 4 MiB.
    private static func requireFits(_ count: (TableSection) -> Int, bytes: Int) throws(CompileRefusal) {
        for section in TableSection.allCases where count(section) > section.maximumCount {
            throw .tooManyRecords(section)
        }
        guard bytes <= TableLimits.totalBytes else { throw .tooLarge }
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

    /// Refuses repeated identifiers, two scopes for one actor and project, and a project scope with no agent.
    private static func check(_ policy: Policy) throws(CompileRefusal) {
        guard Set(policy.scopes.map(\.id)).count == policy.scopes.count else { throw .repeatedScopeID }
        guard Set(policy.rules.map(\.id)).count == policy.rules.count else { throw .repeatedRuleID }
        guard Set(policy.grants.map(\.id)).count == policy.grants.count else { throw .repeatedGrantID }
        var places: Set<ScopePlace> = []
        for scope in policy.scopes {
            guard scope.project == nil || scope.owner.agent != nil else { throw .projectScopeWithoutAgent }
            guard places.insert(ScopePlace(owner: ActorName(scope.owner), project: scope.project)).inserted else {
                throw .twoScopesForOneActorAndProject
            }
        }
    }

    private struct ScopePlace: Hashable {
        let owner: ActorName
        let project: ProjectID?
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

    private func scopeName(_ scope: Scope) throws(CompileRefusal) -> ScopeName {
        try ScopeName(
            id: scope.id.rawValue,
            owner: ActorName(scope.owner),
            project: scope.project?.rawValue,
            fromRegistry: false,
            onNew: scope.onNew,
            preset: scope.preset,
            lists: ScopeList.allCases.map { list throws(CompileRefusal) in
                try entries(scope.entries(list), verdict: list.verdict, agent: scope.owner.agent)
            }
        )
    }

    /// A default scope from the registry's preset for every agent and bot the policy gives no default scope. Never
    /// for an entry of kind `app`: an app has no scope unless the person gives it one.
    private func addRegistryDefaults(to builder: inout TableBuilder) throws(CompileRefusal) {
        let withDefault = Set(builder.scopes.filter { $0.project == nil }.map(\.owner))
        for entry in registry.entries where entry.kind != .app {
            let owner = ActorName(agent: entry.key)
            guard !withDefault.contains(owner) else { continue }
            let preset = Preset.named(PresetKey(entry.defaultScope))
            try builder.scopes.append(ScopeName(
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
            builder.classes += service.domains.map { ClassName(pattern: .name($0.host, shared: false), service: key) }
            builder.classes += service.sharedDomains.map {
                ClassName(pattern: .name($0.host, shared: true), service: key)
            }
            builder.classes += service.blocks.map { ClassName(pattern: .block(TableBlock($0)), service: key) }
        }
    }

    /// The entries one list or rule compiles to. A category, a service and anywhere stay one entry each; the agent's
    /// own model provider becomes its registry hosts; connected services become nothing yet. While the suffix list is
    /// not known, a domain entry and a category or service entry say that a name under their domains matches them
    /// only unconfirmed (bit 4, policy-engine §8.2).
    private func entries(
        _ list: [ScopeEntry],
        verdict: Verdict,
        agent: AgentKey?
    ) throws(CompileRefusal) -> [EntryName] {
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
            case let .domain(name): try [.name(name.host, domainKind(name, verdict: verdict))]
            case let .other(target): [target]
            case .modelProvider: (agent.map(modelHosts) ?? []).map { .name($0.host, .host) }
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

    /// How a domain entry is held. A domain that is a public suffix under either section of the list is refused,
    /// except in an entry that stops (a Never entry, a Stop rule), where it covers the suffix and every name under it.
    /// When the suffix list is not known nothing shows that a domain is not a public suffix: an entry that lets flows
    /// through is held as an exact host, and one that notes, holds or stops stays a domain, which a name under it
    /// then matches only unconfirmed.
    private func domainKind(_ name: DomainName, verdict: Verdict) throws(CompileRefusal) -> TableNameEntry.Kind {
        switch suffixes.registrableDomain(of: name.host, in: .icannAndPrivate) {
        case .notKnown: return EntryEffect(verdict) == .loosens ? .host : .domain
        case .domain: return .domain
        case .none:
            guard verdict == .stop else { throw .domainIsPublicSuffix }
            return .domain
        }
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

/// What an entry's target compiles to, before the suffix list and the registry are read.
private enum EntryForm {
    /// A domain, whose form depends on the suffix list.
    case domain(DomainName)
    /// One entry of a fixed form.
    case other(EntryName.Target)
    /// The agent's model provider's hosts.
    case modelProvider
    /// Nothing yet.
    case nothing

    init(_ target: ScopeEntry.Target) {
        switch target {
        case let .category(key): self = .other(.group(.category, TableString(kind: .categoryKey, text: key.rawValue)))
        case let .service(key): self = .other(.group(.service, TableString(kind: .serviceKey, text: key.rawValue)))
        case let .domain(name): self = .domain(name)
        case let .host(name): self = .other(.name(name.host, .host))
        case let .address(address): self = .other(.block(TableBlock(AddressRange(exactly: address))))
        case let .range(range): self = .other(.block(TableBlock(range)))
        case .anywhere: self = .other(.group(.anywhere, nil))
        case .ownModelProvider: self = .modelProvider
        case .connectedServices: self = .nothing
        }
    }
}
