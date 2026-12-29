// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Sight's own list of browsers: the programs whose far ends it never stores, by who signed them, as one file states
/// them (actors-and-agents §3, "Sight's own list of browsers").
///
/// It is read as the agent registry is, as hostile input and refused whole if any rule fails, with the registry's
/// limits and refusals (`RegistryLimits`, `RegistryRefusal`). `badRuleCount` says that an entry has too few or too many
/// programs, or a program too few or too many file names; `badPath` and `interpreter` speak of a file name.
///
/// It is not `Codable`: the only way to make one is from a file's bytes, through every rule.
public struct BrowserCatalog: Sendable, Equatable {
    /// The schema this version of Sight reads.
    public static let schema = 1

    /// The kind of data file this is, as its `kind` field says. A file for another kind is refused.
    public static let fileKind = "browsers"

    /// Raised with every change to the file that is released; the only field that orders files.
    public let sequence: Int

    /// The day the file says it was updated, for display only.
    public let updated: RegistryDate

    /// The entries, in the order of the file.
    public let entries: [BrowserEntry]

    /// Reads a file's bytes, or refuses them with the first rule they break.
    public init(decoding bytes: some Collection<UInt8>) throws(RegistryRefusal) {
        guard bytes.count <= RegistryLimits.fileBytes else { throw .tooLarge }
        let root = try StructuralPass.read(Array(bytes))
        let head = try RegistryFileHead(root, kind: Self.fileKind, schema: Self.schema, listField: "browsers")
        entries = try Self.entries(head.list)
        sequence = head.sequence
        updated = head.updated
    }
}

private extension BrowserCatalog {
    /// Who signed a program, by its bytes: two programs of a file with one signer and one identifier are refused.
    struct Signature: Hashable {
        let team: [UInt8]?
        let identifier: [UInt8]
    }

    /// Every entry of the list, or the first refusal among them.
    static func entries(_ list: [JSONNode]) throws(RegistryRefusal) -> [BrowserEntry] {
        guard list.count <= RegistryLimits.entries else { throw .tooManyEntries }
        var entries: [BrowserEntry] = []
        // Two names that a person sees as one are one, as in the agent registry.
        var names: Set<String> = []
        var signatures: Set<Signature> = []
        for node in list {
            let entry = try entry(node)
            guard names.insert(entry.name.untrusted).inserted else { throw .repeatedName }
            for program in entry.programs {
                let signature = Signature(
                    team: program.team.map { Array($0.untrusted.utf8) },
                    identifier: Array(program.signingIdentifier.untrusted.utf8)
                )
                guard signatures.insert(signature).inserted else { throw .repeatedSignature }
            }
            entries.append(entry)
        }
        return entries
    }

    static func entry(_ node: JSONNode) throws(RegistryRefusal) -> BrowserEntry {
        let fields = try RegistryFields(node)
        try fields.allow(["name", "kind", "programs"])
        let name = try fields.string("name")
        guard RegistryText.isDisplayText(name) else { throw .badDisplayText }
        guard let kind: BrowserEntry.Kind = try DataFileText.oneOf(fields.string("kind")) else { throw .unknownValue }

        let nodes = try fields.array("programs")
        guard (1 ... RegistryLimits.rules).contains(nodes.count) else { throw .badRuleCount }
        var programs: [BrowserProgram] = []
        for node in nodes {
            try programs.append(program(node, of: kind))
        }
        return BrowserEntry(name: ObservedString(name), kind: kind, programs: programs)
    }

    /// One program. What shows web pages inside other apps is macOS's own, so its entry takes no other maker's.
    static func program(_ node: JSONNode, of kind: BrowserEntry.Kind) throws(RegistryRefusal) -> BrowserProgram {
        let fields = try RegistryFields(node)
        let signer: Signer? = try DataFileText.oneOf(fields.string("kind"))
        let team: String?
        switch signer {
        case .partOfMacOS:
            try fields.allow(["kind", "signingId", "files"])
            team = nil
        case .codeSignature where kind == .browser:
            try fields.allow(["kind", "teamId", "signingId", "files"])
            let given = try fields.string("teamId")
            guard RegistryText.isTeam(given) else { throw .badTeam }
            team = given
        case .codeSignature, nil:
            throw .unknownValue
        }
        let identifier = try fields.string("signingId")
        guard RegistryText.isSigningIdentifier(identifier) else { throw .badSigningIdentifier }
        return try BrowserProgram(
            team: team.map(ObservedString.init),
            signingIdentifier: ObservedString(identifier),
            fileNames: fileNames(fields.array("files"))
        )
    }

    /// The names a program's file was read under. A program with no name could be any whose signature is missing, so
    /// at least one is asked for; and an interpreter's name would put in doubt every script it runs.
    static func fileNames(_ list: [JSONNode]) throws(RegistryRefusal) -> [ObservedString] {
        guard (1 ... RegistryLimits.rules).contains(list.count) else { throw .badRuleCount }
        var names: [ObservedString] = []
        for node in list {
            guard case let .string(name) = node else { throw .wrongType }
            guard RegistryText.isFileName(name) else { throw .badPath }
            guard !RegistryText.isInterpreter(name) else { throw .interpreter }
            names.append(ObservedString(name))
        }
        return names
    }

    /// How a program's `kind` field says who signed it.
    enum Signer: String, CaseIterable {
        case codeSignature
        case partOfMacOS
    }
}
