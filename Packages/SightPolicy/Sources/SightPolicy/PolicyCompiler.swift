// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// Turns the person's policy into the decision table the filter reads, with the knowledge base, the registry, the
/// public suffix list, the sessions the app knows and what each actor has already reached (policy-engine §8).
///
/// It is pure: no I/O and no clock, and the same inputs give the same table, whatever order the policy lists things
/// in. It refuses a policy the table cannot hold safely (`CompileRefusal`, policy-engine §8.3); the app then keeps
/// the last table it sent.
public struct PolicyCompiler: Sendable {
    /// The agent registry: each agent's model hosts, and the scope preset an agent or bot starts with.
    public let registry: AgentRegistry

    /// The destination knowledge base.
    public let classes: DestinationClasses

    /// The public suffix list, to refuse a domain that is a public suffix.
    public let suffixes: PublicSuffixList

    /// Makes a compiler for one registry, knowledge base and suffix list.
    public init(registry: AgentRegistry, classes: DestinationClasses, suffixes: PublicSuffixList) {
        self.registry = registry
        self.classes = classes
        self.suffixes = suffixes
    }

    /// The decision table for a policy, the sessions the app knows, and what each actor has already reached.
    public func compile(
        _ policy: Policy,
        sessions: [FlowSession] = [],
        history: DestinationHistory = .none
    ) throws(CompileRefusal) -> DecisionTable {
        try Self.check(policy)
        try Self.check(sessions)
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
        builder.sessions = sessions.map(SessionName.init)
        builder.add(history)
        builder.paused = Set(policy.paused.actors.map(ActorName.init))

        let table = builder.build(header: TableHeader(
            generation: policy.generation,
            knowledgeBase: classes.identity,
            mode: policy.mode,
            settings: policy.settings,
            allAgentsPaused: policy.paused.allAgents,
            suffixListNotKnown: suffixes.refusal != nil
        ))
        for section in TableSection.allCases where table.count(section) > section.maximumCount {
            throw .tooManyRecords(section)
        }
        guard table.encodedByteCount <= TableLimits.totalBytes else { throw .tooLarge }
        return table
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

    /// Refuses a session listed twice and a chain the table cannot hold.
    private static func check(_ sessions: [FlowSession]) throws(CompileRefusal) {
        var roots: Set<RootName> = []
        for session in sessions {
            guard roots.insert(RootName(session.root)).inserted else { throw .sessionListedTwice }
            guard session.chain.sessions.count <= TableLimits.sessionsInChain, session.chain.leftOut >= 0 else {
                throw .sessionChainNotValid
            }
        }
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
    /// own model provider becomes its registry hosts; connected services become nothing yet.
    private func entries(
        _ list: [ScopeEntry],
        verdict: Verdict,
        agent: AgentKey?
    ) throws(CompileRefusal) -> [EntryName] {
        var compiled: [EntryName] = []
        for entry in list {
            let terms = TableEntryTerms(verdict: verdict, direction: entry.direction, ports: entry.ports)
            let targets: [EntryName.Target] = switch EntryForm(entry.target) {
            case let .domain(name): try [.name(name.host, domainKind(name, verdict: verdict))]
            case let .other(target): [target]
            case .modelProvider: (agent.map(modelHosts) ?? []).map { .name($0.host, .host) }
            case .nothing: []
            }
            compiled += targets.map { EntryName(target: $0, terms: terms) }
        }
        return compiled
    }

    /// How a domain entry is held: as a domain, refusing one that is a public suffix under either section of the
    /// list; but when the suffix list is not known and the entry lets flows through, as an exact host, since nothing
    /// shows that the domain is not a public suffix. An entry that notes, holds or stops stays a domain: it can only
    /// cover more than it should, never less.
    private func domainKind(_ name: DomainName, verdict: Verdict) throws(CompileRefusal) -> TableNameEntry.Kind {
        switch suffixes.registrableDomain(of: name.host, in: .icannAndPrivate) {
        case .notKnown: EntryEffect(verdict) == .loosens ? .host : .domain
        case .domain: .domain
        case .none: throw .domainIsPublicSuffix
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
