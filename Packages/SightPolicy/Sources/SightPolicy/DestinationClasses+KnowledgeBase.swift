// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// The adapter from the knowledge base that was read (M2-09) to the classes the compiler compiles (M3-22 part a).
extension DestinationClasses {
    /// Makes the classes of a knowledge base that was read and checked, and the identity its digest gives.
    ///
    /// Every service of the file is a service here, whatever the state of the public suffix list: a service is never
    /// left out, since a Never on it would then match nothing. A domain is the service's own only through
    /// `scopeDomains(of:)`, the one door by which a category or a service expands (destinations.md §6.4). That door
    /// gives nothing unless every domain was checked against the list (`suffixCheck`); then every domain goes in as
    /// shared, which is how the knowledge base's own lookup answers (§6.5). A shared domain names its service and never
    /// widens a scope. No block and no port: schema 1 has neither.
    ///
    /// A knowledge base that lists nothing (`DestinationKnowledgeBase.listingNothing`, sequence 0, which no file may
    /// have) has identity `.none` and no service, so every category and service entry matches nothing.
    ///
    /// Refuses, with a case that names the rule and nothing of the text, a service key or a domain the policy's own
    /// rules do not allow, and a digest of fewer than 8 bytes for a file. In practice the knowledge base's reader and
    /// the policy hold the same rules, so these never happen; what is never done is to drop a service or a domain.
    public init(
        knowledgeBase: DestinationKnowledgeBase,
        digest: some Collection<UInt8>
    ) throws(CompileRefusal) {
        let identity = try Self.identity(of: knowledgeBase, digest: digest)
        var services: [Service] = []
        services.reserveCapacity(knowledgeBase.services.count)
        for service in knowledgeBase.services {
            let own = knowledgeBase.scopeDomains(of: service.key)
            let ownSet = Set(own)
            // What the door does not give is shared, never lost: the domains of a list that was not checked, and any
            // domain the door leaves out.
            let shared = service.sharedDomains + service.domains.filter { !ownSet.contains($0) }
            try services.append(Self.service(
                key: service.key.rawValue,
                category: service.category,
                own: own.map(\.untrusted),
                shared: shared.map(\.untrusted)
            ))
        }
        try self.init(identity: identity, services: services)
    }

    /// One service of the knowledge base, its texts read by the policy's rules. The texts, not the knowledge base's own
    /// types, so that a test can hand it text the policy refuses.
    static func service(
        key: String,
        category: DestinationCategory,
        own: [String],
        shared: [String]
    ) throws(CompileRefusal) -> Service {
        let serviceKey: ServiceKey
        do {
            serviceKey = try ServiceKey(key)
        } catch {
            throw .knowledgeBaseKeyNotAllowed
        }
        return try Service(
            key: serviceKey,
            category: CategoryKey(category),
            domains: domains(own),
            sharedDomains: domains(shared),
            scoring: scoring(of: category)
        )
    }

    private static func domains(_ names: [String]) throws(CompileRefusal) -> [DomainName] {
        var domains: [DomainName] = []
        domains.reserveCapacity(names.count)
        for name in names {
            do {
                try domains.append(DomainName(name))
            } catch {
                throw .knowledgeBaseDomainNotAllowed
            }
        }
        return domains
    }

    /// How a category counts in the score (policy-engine §4): a model provider, a code host or a package registry lowers
    /// it. No category is set to move data out: that would say, in the public file, that a named company's services are
    /// often used to move data out, which is not decided (decisions #56 e).
    static func scoring(of category: DestinationCategory) -> Scoring {
        switch category {
        case .modelProviders, .codeHosting, .packageRegistries: .lowersScore
        case .documentation, .messaging, .analytics, .contentDelivery: []
        }
    }

    private static func identity(
        of knowledgeBase: DestinationKnowledgeBase,
        digest: some Collection<UInt8>
    ) throws(CompileRefusal) -> Identity {
        // Sequence 0 is the knowledge base that lists nothing, which comes from no file and so has no digest.
        guard knowledgeBase.sequence != 0 else { return .none }
        guard let identity = Identity(sequence: UInt64(clamping: knowledgeBase.sequence), digest: digest) else {
            throw .knowledgeBaseDigestTooShort
        }
        return identity
    }
}
