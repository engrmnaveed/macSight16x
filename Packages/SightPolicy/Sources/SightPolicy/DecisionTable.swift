// SPDX-License-Identifier: Apache-2.0

/// What the app sends the network filter: a policy compiled with the knowledge base, the registry, the sessions the
/// app knows and what each actor has already reached, in fixed-size records the filter can read without the app
/// (policy-engine §8).
///
/// It is made only by `PolicyCompiler`, from a policy, or by `TableDecoder`, from bytes that pass every check, so
/// every value holds the table's rules. Its one coded form is the table's bytes (`TableEncoder`): it is not
/// `Codable`.
public struct DecisionTable: Sendable, Equatable {
    /// The header.
    public let header: TableHeader

    let strings: [TableString]
    let actors: [TableActor]
    let services: [TableService]
    let classes: [TableClass]
    let scopes: [TableScope]
    let nameEntries: [TableNameEntry]
    let addressEntries: [TableAddressEntry]
    let groupEntries: [TableGroupEntry]
    let rules: [TableRule]
    let grants: [TableGrant]
    let sessions: [TableSession]
    let knownNames: [TableKnownName]
    let knownAddresses: [TableKnownAddress]
    let usualUpload: [TableUsualUpload]
    let paused: [UInt32]

    /// The number of records in a section; for the string pool, its bytes.
    public func count(_ section: TableSection) -> Int {
        counts[Int(section.rawValue) - 1]
    }

    /// Every section's count, in the order of `TableSection`.
    private var counts: [Int] {
        [
            strings.reduce(0) { $0 + 2 + $1.bytes.count }, actors.count, services.count, classes.count, scopes.count,
            nameEntries.count, addressEntries.count, groupEntries.count, rules.count, grants.count, sessions.count,
            knownNames.count, knownAddresses.count, usualUpload.count, paused.count,
        ]
    }

    /// The number of bytes the table takes once encoded.
    public var encodedByteCount: Int {
        TableSection.allCases.reduce(TableLimits.firstSectionOffset) { $0 + count($1) * $1.recordBytes }
    }
}
