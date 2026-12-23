// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The agents, bots and apps a registry file states, read as hostile input and refused whole if any rule fails
/// (actors-and-agents §3).
///
/// Reading goes in this order, and stops at the first refusal: the size, before anything else; a structural pass
/// that refuses nesting deeper than `RegistryLimits.depth`, an object naming a key twice and anything not strict
/// JSON, without recursion; the schema, before any other field, so that a newer file is told apart; the
/// placeholder `VERIFY` anywhere; then every field and every rule of the schema, with what the file's strings would
/// cost the decision table's string pool counted as they are read (`RegistryLimits.tablePoolBytes`); and last the
/// lookups the matcher uses, which refuse two rules claiming one signature or one path. Nothing here reads a file
/// from disk or checks a signature: the caller verifies the bytes first.
///
/// It is not `Codable`: the only way to make one is from a file's bytes, through every rule.
public struct AgentRegistry: Sendable, Equatable {
    /// The schema this version of Sight reads.
    public static let schema = 1

    /// The kind of data file a registry is, as its `kind` field says. A file for another kind is refused.
    public static let fileKind = "agents"

    /// Raised with every signed release; the only field that orders files.
    public let sequence: Int

    /// The day the file says it was updated, for display only.
    public let updated: RegistryDate

    /// The entries, in the order of the file.
    public let entries: [RegistryEntry]

    /// The matcher's lookups.
    let index: RegistryIndex

    /// Reads a registry file's bytes, or refuses them with the first rule they break.
    public init(decoding bytes: some Collection<UInt8>) throws(RegistryRefusal) {
        guard bytes.count <= RegistryLimits.fileBytes else { throw .tooLarge }
        let root = try StructuralPass.read(Array(bytes))
        try self.init(root: root)
    }
}

extension AgentRegistry {
    /// A registry that lists nothing, so that nothing is recognized: what is used when no registry file can be. It
    /// comes from no file, so its sequence is 0, which no file may have, and its day is a placeholder, the earliest a
    /// file may give, which a real file may also give: it is never shown (`AgentMatcher.empty`).
    static let empty = AgentRegistry(listingNothing: ())

    private init(listingNothing _: Void) {
        sequence = 0
        updated = .earliest
        entries = []
        index = RegistryIndex()
    }
}

extension AgentRegistry {
    private enum Field {
        static let schema = "schema"
        static let kind = "kind"
        static let sequence = "sequence"
        static let updated = "updated"
        static let agents = "agents"
        static let root = [schema, kind, sequence, updated, agents]

        static let key = "key"
        static let name = "name"
        static let vendor = "vendor"
        static let surface = "surface"
        static let sessionRoot = "sessionRoot"
        static let match = "match"
        static let modelHosts = "modelHosts"
        static let defaultScope = "defaultScope"
        static let entry = [key, name, vendor, kind, surface, sessionRoot, match, modelHosts, defaultScope]

        static let teamId = "teamId"
        static let signingId = "signingId"
        static let directory = "directory"
        static let signatureRule = [kind, teamId, signingId]
        static let pathRule = [kind, directory, name]
    }

    private init(root: JSONNode) throws(RegistryRefusal) {
        let file = try Fields(root)
        guard case let .number(schemaText) = try file.value(Field.schema) else { throw .wrongType }
        guard let schema = Self.wholeNumber(schemaText), schema >= 1 else { throw .unsupportedSchema }
        guard schema <= Self.schema else { throw .newerSchema }
        guard !Self.hasPlaceholder(root) else { throw .placeholder }
        try file.allow(Field.root)

        guard try file.string(Field.kind).utf8.elementsEqual(Self.fileKind.utf8) else { throw .wrongFileKind }
        guard case let .number(sequenceText) = try file.value(Field.sequence) else { throw .wrongType }
        guard let sequence = Self.wholeNumber(sequenceText), sequence >= 1 else { throw .badSequence }
        guard let updated = try RegistryDate(text: file.string(Field.updated)) else { throw .badDate }
        let (entries, index) = try Self.entries(file.array(Field.agents))

        self.sequence = sequence
        self.updated = updated
        self.entries = entries
        self.index = index
    }

    /// Every entry of the list, and the lookups their rules make, or the first refusal among them.
    private static func entries(_ list: [JSONNode]) throws(RegistryRefusal) -> ([RegistryEntry], RegistryIndex) {
        guard list.count <= RegistryLimits.entries else { throw .tooManyEntries }
        var entries: [RegistryEntry] = []
        var keys: Set<[UInt8]> = []
        // Names are shown, so two that a person sees as one are one: Swift's own `String` equality, which calls
        // canonically equivalent text equal, is the right test here and only here. Keys and rules stay byte for byte.
        var names: Set<String> = []
        var index = RegistryIndex()
        var cost = PoolCost()
        for node in list {
            let entry = try entry(node, cost: &cost)
            guard keys.insert(Array(entry.key.rawValue.utf8)).inserted else { throw .repeatedKey }
            guard names.insert(entry.name.untrusted).inserted else { throw .repeatedName }
            try index.add(entry.rules)
            entries.append(entry)
        }
        return (entries, index)
    }

    /// One entry, in the order of the schema's rules: its fields, key, name and vendor, kind and surface; what its key
    /// adds to the cost to the decision table's pool, if it is an agent or a bot; whether it starts sessions; its
    /// rules; its model hosts, each counted after its own rules; its default scope. Whether its key, name or rules
    /// came before is checked by the caller, after this.
    private static func entry(_ node: JSONNode, cost: inout PoolCost) throws(RegistryRefusal) -> RegistryEntry {
        let fields = try Fields(node)
        try fields.allow(Field.entry)

        let key = try fields.string(Field.key)
        guard RegistryText.isKey(key) else { throw .badKey }
        guard !key.utf8.starts(with: AgentKey.toldPrefix.utf8) else { throw .reservedKey }
        let name = try fields.string(Field.name)
        let vendor = try fields.string(Field.vendor)
        guard RegistryText.isDisplayText(name), RegistryText.isDisplayText(vendor) else { throw .badDisplayText }
        guard let kind: RegistryEntry.Kind = try oneOf(fields.string(Field.kind)),
              let surface: RegistryEntry.Surface = try oneOf(fields.string(Field.surface))
        else { throw .unknownValue }
        // An agent's or a bot's key names the default scope the compiler gives it; an app's key never reaches the
        // table from the registry, since an app has no scope unless the person gives it one.
        if kind != .app {
            try cost.count(stringBytes: key.utf8.count)
        }
        let isSessionRoot = try fields.bool(Field.sessionRoot)
        guard !(kind == .app && isSessionRoot) else { throw .appStartsSessions }
        guard !(surface == .browser && isSessionRoot) else { throw .browserStartsSessions }

        let ruleNodes = try fields.array(Field.match)
        guard (1 ... RegistryLimits.rules).contains(ruleNodes.count) else { throw .badRuleCount }
        var rules: [RegistryRule] = []
        for ruleNode in ruleNodes {
            try rules.append(rule(ruleNode))
        }
        let hosts = try modelHosts(fields.array(Field.modelHosts), cost: &cost)
        guard let defaultScope: RegistryEntry.ScopePreset = try oneOf(fields.string(Field.defaultScope)) else {
            throw .unknownValue
        }

        return RegistryEntry(
            key: AgentKey(rawValue: key),
            name: ObservedString(name),
            vendor: ObservedString(vendor),
            kind: kind,
            surface: surface,
            isSessionRoot: isSessionRoot,
            rules: rules,
            modelHosts: hosts,
            defaultScope: defaultScope
        )
    }

    /// An entry's model hosts, each a host name in the written form of the one host-name rule (`HostName` in
    /// `SightCore`), and none twice. The written form keeps out a last label that starts with a digit, as the end of an
    /// IPv4 address does; it does not make a host a name for sure: `localhost.localdomain` and a name that resolves to
    /// a local address read.
    ///
    /// Each host is counted in the cost to the decision table's pool after its own rules and before it is kept, and
    /// only if no earlier host of the file was the same: the pool keeps it once.
    private static func modelHosts(_ list: [JSONNode], cost: inout PoolCost) throws(RegistryRefusal)
        -> [ObservedString]
    {
        guard list.count <= RegistryLimits.modelHosts else { throw .tooManyHosts }
        var hosts: [String] = []
        for node in list {
            guard case let .string(host) = node else { throw .wrongType }
            let name: HostName
            do {
                name = try HostName(written: host)
            } catch {
                throw .badHost
            }
            guard !hosts.contains(where: { $0.utf8.elementsEqual(host.utf8) }) else { throw .repeatedHost }
            try cost.count(host: name)
            hosts.append(host)
        }
        return hosts.map(ObservedString.init)
    }

    /// What the strings read so far would cost the decision table's pool (`RegistryLimits.tablePoolBytes`), and the
    /// model hosts already counted. Keys are not kept here: a repeated key refuses the file.
    private struct PoolCost {
        /// At most the limit, plus one string of at most `RegistryLimits.stringBytes` and two, after any count: a count
        /// past the limit throws. So the sum cannot overflow.
        private var bytes = 0
        private var hosts: Set<[UInt8]> = []

        /// Counts one string the table would keep, before it is kept, and refuses a file past the limit.
        mutating func count(stringBytes: Int) throws(RegistryRefusal) {
            bytes += stringBytes + RegistryLimits.poolBytesPerString
            guard bytes <= RegistryLimits.tablePoolBytes else { throw .tooCostlyForTable }
        }

        /// Counts a model host the first time the file lists it.
        mutating func count(host: HostName) throws(RegistryRefusal) {
            let hostBytes = Array(host.untrustedBytes)
            guard hosts.insert(hostBytes).inserted else { return }
            try count(stringBytes: hostBytes.count)
        }
    }

    private static func rule(_ node: JSONNode) throws(RegistryRefusal) -> RegistryRule {
        let fields = try Fields(node)
        let kind = try fields.string(Field.kind)
        if kind.utf8.elementsEqual(MatchRule.codeSignature.rawValue.utf8) {
            try fields.allow(Field.signatureRule)
            let team = try fields.string(Field.teamId)
            guard RegistryText.isTeam(team) else { throw .badTeam }
            let signingIdentifier = try fields.string(Field.signingId)
            guard RegistryText.isSigningIdentifier(signingIdentifier) else { throw .badSigningIdentifier }
            return .codeSignature(team: ObservedString(team), signingIdentifier: ObservedString(signingIdentifier))
        }
        if kind.utf8.elementsEqual(MatchRule.executablePath.rawValue.utf8) {
            try fields.allow(Field.pathRule)
            let folder = try fields.string(Field.directory)
            let name = try fields.string(Field.name)
            guard RegistryText.isFolder(folder), RegistryText.isFileName(name) else { throw .badPath }
            guard !RegistryText.isSystemFolder(folder) else { throw .systemFolder }
            guard !RegistryText.isSharedFolder(folder) else { throw .sharedFolder }
            guard !RegistryText.isInterpreter(name) else { throw .interpreter }
            return .executablePath(folder: ObservedString(folder), name: ObservedString(name))
        }
        throw .unknownValue
    }

    /// The case of a fixed list whose raw value is this text, byte for byte, or `nil` (`DataFileText.oneOf`).
    private static func oneOf<Value: CaseIterable & RawRepresentable>(_ text: String) -> Value?
        where Value.RawValue == String
    {
        DataFileText.oneOf(text)
    }

    /// A whole number of at least 0 written with digits only, or `nil`. Eighteen digits at most, so it fits
    /// (`DataFileText.wholeNumber`).
    private static func wholeNumber(_ text: String) -> Int? {
        DataFileText.wholeNumber(text)
    }

    /// Whether the placeholder appears in any key or string, looked for without recursion
    /// (`DataFileText.hasPlaceholder(in:)`).
    private static func hasPlaceholder(_ root: JSONNode) -> Bool {
        DataFileText.hasPlaceholder(in: root)
    }
}

/// The members of one JSON object, read by exact key: the fields every kind of data file shares (`DataFileFields` in
/// SightCore), with each of its refusals put as the registry's case of the same name.
private struct Fields {
    let fields: DataFileFields

    /// The object's members, or a refusal if the value is not an object.
    init(_ node: JSONNode) throws(RegistryRefusal) {
        fields = try Self.mapped { () throws(DataFileFieldRefusal) in try DataFileFields(node) }
    }

    /// Refuses a member whose key is not one of these.
    func allow(_ keys: [String]) throws(RegistryRefusal) {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.allow(keys) }
    }

    /// The value under a key, compared byte for byte, or a refusal if there is none.
    func value(_ key: String) throws(RegistryRefusal) -> JSONNode {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.value(key) }
    }

    func string(_ key: String) throws(RegistryRefusal) -> String {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.string(key) }
    }

    func bool(_ key: String) throws(RegistryRefusal) -> Bool {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.bool(key) }
    }

    func array(_ key: String) throws(RegistryRefusal) -> [JSONNode] {
        try Self.mapped { () throws(DataFileFieldRefusal) in try fields.array(key) }
    }

    /// What `read` gives, or its refusal as the registry's case of the same name.
    private static func mapped<Value>(_ read: () throws(DataFileFieldRefusal) -> Value) throws(RegistryRefusal)
        -> Value
    {
        do throws(DataFileFieldRefusal) {
            return try read()
        } catch {
            throw RegistryRefusal(error)
        }
    }
}
