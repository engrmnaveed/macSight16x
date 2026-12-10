// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One section of the decision table's encoded form, in the order the table holds them (policy-engine §8.1). The raw
/// value is the section's number in the table's directory.
public enum TableSection: UInt16, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// The string pool: every name and key the other sections name, once each, sorted.
    case strings = 1
    /// Every actor the table names: agents by key, apps by signature, macOS.
    case actors = 2
    /// The knowledge base's services: key, category, scoring and ports.
    case services = 3
    /// The knowledge base's domains and blocks, each with its service.
    case classes = 4
    /// Every scope, sorted by owner and project.
    case scopes = 5
    /// Entries on a domain or a host name.
    case nameEntries = 6
    /// Entries on a block of addresses.
    case addressEntries = 7
    /// Entries on a category, a service, or anywhere.
    case groupEntries = 8
    /// The person's rules, in the order they are applied.
    case rules = 9
    /// Time-boxed grants.
    case grants = 10
    /// The sessions the app knows: project and enclosing sessions.
    case sessions = 11
    /// The services and names each actor, and this Mac, has already reached.
    case knownNames = 12
    /// The addresses each actor, and this Mac, has already reached.
    case knownAddresses = 13
    /// Each actor's usual upload.
    case usualUpload = 14
    /// The actors paused one by one.
    case paused = 15

    /// The bytes of one record in format version 1. The string pool's records are single bytes.
    public var recordBytes: Int {
        switch self {
        case .strings: 1
        case .actors: 12
        case .services: 28
        case .classes: 28
        case .scopes: 76
        case .nameEntries: 12
        case .addressEntries: 28
        case .groupEntries: 12
        case .rules: 64
        case .grants: 80
        case .sessions: 128
        case .knownNames: 12
        case .knownAddresses: 24
        case .usualUpload: 16
        case .paused: 4
        }
    }

    /// The most records the section may hold; for the string pool, the most bytes.
    public var maximumCount: Int {
        switch self {
        case .strings: 1 << 20
        case .actors: 1024
        case .services: 2048
        case .classes: 65536
        case .scopes: 4096
        case .nameEntries, .addressEntries, .groupEntries: 131_072
        case .rules: 4096
        case .grants: 4096
        case .sessions: 1024
        case .knownNames, .knownAddresses: 65536
        case .usualUpload, .paused: 1024
        }
    }
}
