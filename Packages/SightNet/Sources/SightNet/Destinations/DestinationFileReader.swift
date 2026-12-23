// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads the fields of a knowledge base file once the strict reader for data files has read its structure, and checks
/// every rule of schema 1 (destinations.md §6.1, §6.2). The index that `DestinationKnowledgeBase` builds afterwards
/// checks the two rules that need every domain at once.
enum DestinationFileReader {
    /// What a file states, once every field has passed its rule.
    struct File {
        let sequence: Int
        let updated: DataFileDate
        let services: [DestinationService]
        let suffixCheck: DestinationSuffixCheck
    }

    private enum Field {
        static let schema = "schema"
        static let kind = "kind"
        static let sequence = "sequence"
        static let updated = "updated"
        static let services = "services"
        static let root = [schema, kind, sequence, updated, services]

        static let key = "key"
        static let name = "name"
        static let owner = "owner"
        static let category = "category"
        static let description = "description"
        static let domains = "domains"
        static let sharedDomains = "sharedDomains"
        static let sources = "sources"
        static let service = [key, name, owner, category, description, domains, sharedDomains, sources]
    }

    /// Reads the file's value, checking each domain against `suffixes`, or refuses it with the first rule it breaks.
    static func read(_ root: DataFileNode, suffixes: PublicSuffixList) throws(DestinationRefusal) -> File {
        let file = try Fields(root)
        guard case let .number(schemaText) = try file.value(Field.schema) else { throw .wrongType }
        guard let schema = DataFileText.wholeNumber(schemaText), schema >= 1 else { throw .unsupportedSchema }
        guard schema <= DestinationKnowledgeBase.schema else { throw .newerSchema }
        guard !DataFileText.hasPlaceholder(in: root) else { throw .placeholder }
        // The kind before the fields, so that another kind of data file is refused as such, not for its fields.
        guard try file.string(Field.kind).utf8.elementsEqual(DestinationKnowledgeBase.fileKind.utf8) else {
            throw .wrongFileKind
        }
        try file.allow(Field.root)

        guard case let .number(sequenceText) = try file.value(Field.sequence) else { throw .wrongType }
        guard let sequence = DataFileText.wholeNumber(sequenceText), sequence >= 1 else { throw .badSequence }
        guard let updated = try DataFileDate(text: file.string(Field.updated)) else { throw .badDate }

        let list = try file.array(Field.services)
        guard list.count <= DestinationLimits.services else { throw .tooManyServices }
        var reading = Reading(suffixes: suffixes)
        var services: [DestinationService] = []
        services.reserveCapacity(list.count)
        for node in list {
            try services.append(reading.service(node))
        }
        let suffixCheck: DestinationSuffixCheck = suffixes.refusal.map { .notChecked($0) } ?? .checked
        return File(sequence: sequence, updated: updated, services: services, suffixCheck: suffixCheck)
    }

    /// What reading has seen so far, for the rules that compare one service with those before it.
    private struct Reading {
        let suffixes: PublicSuffixList
        var keys: Set<DestinationServiceKey> = []
        /// Names are shown, so two that a person sees as one are one: Swift's own `String` equality, which calls
        /// canonically equivalent text equal, is the right test here and only here. Keys and domains stay byte for
        /// byte.
        var names: Set<String> = []
        var domainCount = 0
        /// What the strings read so far would cost the decision table's pool (`DestinationLimits.tablePoolBytes`), and
        /// the categories already counted, since the pool keeps a category once.
        var poolBytes = 0
        var categories: Set<DestinationCategory> = []

        init(suffixes: PublicSuffixList) {
            self.suffixes = suffixes
        }

        /// Counts one string the table would keep, before it is kept, and refuses a file past the limit.
        private mutating func count(poolString bytes: Int) throws(DestinationRefusal) {
            poolBytes += bytes + DestinationLimits.poolBytesPerString
            guard poolBytes <= DestinationLimits.tablePoolBytes else { throw .tooCostlyForTable }
        }

        /// One service, in the order of the schema's rules: its fields, key, texts, category, domains and sources, then
        /// whether its key or name came before.
        mutating func service(_ node: DataFileNode) throws(DestinationRefusal) -> DestinationService {
            let fields = try Fields(node)
            try fields.allow(Field.service)

            let keyText = try fields.string(Field.key)
            guard DataFileText.isKey(keyText, maximumBytes: DestinationLimits.keyBytes) else { throw .badKey }
            let name = try fields.string(Field.name)
            let owner = try fields.string(Field.owner)
            let summary = try fields.string(Field.description)
            guard DataFileText.isDisplayText(name, maximumBytes: DestinationLimits.nameBytes),
                  DataFileText.isDisplayText(owner, maximumBytes: DestinationLimits.nameBytes),
                  DataFileText.isDisplayText(summary, maximumBytes: DestinationLimits.descriptionBytes)
            else { throw .badDisplayText }
            guard let category: DestinationCategory = try DataFileText.oneOf(fields.string(Field.category)) else {
                throw .unknownValue
            }
            try count(poolString: keyText.utf8.count)
            if categories.insert(category).inserted {
                try count(poolString: category.rawValue.utf8.count)
            }
            let (domains, sharedDomains) = try domainLists(fields)
            try Self.checkSources(fields.array(Field.sources))

            let key = DestinationServiceKey(checked: keyText)
            guard keys.insert(key).inserted else { throw .repeatedKey }
            guard names.insert(name).inserted else { throw .repeatedName }
            return DestinationService(
                key: key,
                name: ObservedString(name),
                owner: ObservedString(owner),
                category: category,
                summary: ObservedString(summary),
                domains: domains,
                sharedDomains: sharedDomains
            )
        }

        /// A service's domains and shared domains: their counts, the file's count so far, then each domain's rules and
        /// what it adds to the table's pool, which is counted before the domain is kept.
        ///
        /// A domain may not be a public suffix under either section, nor have one beneath it: a private-section
        /// suffix, such as one company's ending for its customers' pages, would name every customer under it as the
        /// company, and so would any name above it. Such a name may only be shared. A shared domain may not be a suffix
        /// of the ICANN section. A list that was refused or not read knows no suffix, which none of these checks takes
        /// for "none": the knowledge base then treats every match as shared (`DestinationSuffixCheck`).
        private mutating func domainLists(_ fields: Fields) throws(DestinationRefusal) -> ([HostName], [HostName]) {
            let domainNodes = try fields.array(Field.domains)
            let sharedNodes = try fields.array(Field.sharedDomains)
            guard (1 ... DestinationLimits.domains).contains(domainNodes.count),
                  sharedNodes.count <= DestinationLimits.sharedDomains
            else { throw .badDomainCount }
            domainCount += domainNodes.count + sharedNodes.count
            guard domainCount <= DestinationLimits.domainsInFile else { throw .tooManyDomains }
            var domains: [HostName] = []
            for domainNode in domainNodes {
                let domain = try Self.domain(domainNode)
                guard suffixes.registrableDomain(of: domain, in: .icannAndPrivate) != .none else { throw .publicSuffix }
                switch suffixes.publicSuffix(beneath: domain) {
                case .present:
                    throw .publicSuffixBeneath
                case .absent:
                    break
                case .notKnown:
                    // Kept, as for `.absent`, so that the knowledge base stays in use when the list cannot be. Only a
                    // list that was refused or not read answers this, and then `suffixCheck` is `.notChecked`: every
                    // match is shared, and nothing that lets flows through reaches a name under the domain
                    // (destinations.md §6.5, `DestinationSuffixBeneathTests`).
                    break
                }
                try count(poolString: domain.untrustedBytes.count)
                domains.append(domain)
            }
            var sharedDomains: [HostName] = []
            for sharedNode in sharedNodes {
                let domain = try Self.domain(sharedNode)
                guard suffixes.registrableDomain(of: domain, in: .icann) != .none else { throw .sharedICANNSuffix }
                try count(poolString: domain.untrustedBytes.count)
                sharedDomains.append(domain)
            }
            return (domains, sharedDomains)
        }

        /// A service's sources: one to four, each a source by `isSource`. They are not kept.
        private static func checkSources(_ nodes: [DataFileNode]) throws(DestinationRefusal) {
            guard (1 ... DestinationLimits.sources).contains(nodes.count) else { throw .badSourceCount }
            for node in nodes {
                guard case let .string(source) = node else { throw .wrongType }
                guard isSource(source) else { throw .badSource }
            }
        }

        /// A domain in the written form of the host-name rule, of no more labels than a list can hold, with no
        /// reserved label and not a special-use name.
        private static func domain(_ node: DataFileNode) throws(DestinationRefusal) -> HostName {
            guard case let .string(text) = node else { throw .wrongType }
            let domain: HostName
            do {
                domain = try HostName(written: text)
            } catch {
                throw .badDomain
            }
            guard domain.isListable else { throw .domainHasTooManyLabels }
            let bytes = domain.untrustedBytes
            guard !DestinationDomainRules.hasReservedLabel(bytes) else { throw .reservedLabel }
            guard !DestinationDomainRules.isSpecialUse(bytes) else { throw .specialUseName }
            return domain
        }
    }

    /// A source: `https://`, then a host of at least one byte before any `/`, `?` or `#`; printable ASCII with no
    /// space; at most `DestinationLimits.sourceBytes` bytes. It is checked so that a reviewer can follow it, and then
    /// dropped: the app never opens, shows or logs a source.
    static func isSource(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        let scheme = Array("https://".utf8)
        guard bytes.count <= DestinationLimits.sourceBytes, bytes.count > scheme.count,
              bytes[..<scheme.count].elementsEqual(scheme),
              bytes.allSatisfy({ (0x21 ... 0x7E).contains($0) })
        else { return false }
        let first = bytes[scheme.count]
        return first != UInt8(ascii: "/") && first != UInt8(ascii: "?") && first != UInt8(ascii: "#")
    }
}

/// The members of one object, read by exact key: the fields every kind of data file shares (`DataFileFields`), with
/// each of its refusals put as the knowledge base's case of the same name.
private struct Fields {
    let fields: DataFileFields

    init(_ node: DataFileNode) throws(DestinationRefusal) {
        fields = try Self.mapped { () throws(DataFileFieldRefusal) in try DataFileFields(node) }
    }

    func allow(_ keys: [String]) throws(DestinationRefusal) {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.allow(keys) }
    }

    func value(_ key: String) throws(DestinationRefusal) -> DataFileNode {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.value(key) }
    }

    func string(_ key: String) throws(DestinationRefusal) -> String {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.string(key) }
    }

    func array(_ key: String) throws(DestinationRefusal) -> [DataFileNode] {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.array(key) }
    }

    /// What `read` gives, or its refusal as the knowledge base's case of the same name.
    private static func mapped<Value>(_ read: () throws(DataFileFieldRefusal) -> Value) throws(DestinationRefusal)
        -> Value
    {
        do throws(DataFileFieldRefusal) {
            return try read()
        } catch {
            throw DestinationRefusal(error)
        }
    }
}
