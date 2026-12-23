// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightNet

/// How the decision table's sections and its 4 MiB are divided between the inputs a table is compiled from
/// (policy-engine §8.5), so that inputs which were each accepted always fit in it together and a pause always has
/// room.
///
/// The readers of the knowledge base and of the registry bound what a file may hold. The most any file can take is set
/// aside here, whatever the files in use take, and a policy is checked against the rest where it is saved
/// (`AdmittedPolicy`): no later data file can then make its compile refuse. `TablePoolBudget` divides the string pool,
/// which is the `strings` section here. The sessions the app knows and what each actor has already reached have no
/// share: they take what is left, and what does not fit is left out (`ObservedFit`).
///
/// From the first release the policy's figures and the pauses' may be raised and never lowered, so that a policy an
/// older version admitted is always admitted. They are therefore written out, not worked out from the readers' limits.
/// For the same reason what a policy counts as (`Policy.tableRecords`, `tablePoolBytes`) must never grow. An entry
/// for the connected services counts as nothing because it compiles to nothing: whoever makes it name something gives
/// those records and strings a share of their own.
public enum TableBudget {
    /// The most bytes a policy's scopes, rules and grants may take of a table, records and strings: 2.75 MiB.
    public static let policyBytes = 2_883_584

    /// The most actors that may be paused one by one: every agent and bot a registry can list, and 64 more. Pausing
    /// every agent at once is not one of them, and is never refused.
    public static let pausedActors = 320

    /// The most scopes one agent may have in a policy, its default one included. It bounds what a decision looks
    /// through, not what the table holds: a flow whose project is not known is held to every scope of its agent, and
    /// so is each session around it. The registry's default scope for an agent that has none in the policy is one more.
    public static let scopesOfOneAgent = 128

    /// The most entries all the lists of one agent's scopes may have together, as `Policy.tableRecords` counts them.
    /// An app and macOS have one scope each, which no project multiplies, and only the shares below bound its lists.
    public static let entriesOfOneAgent = 4096

    /// The most records a policy's scopes, rules and grants may put in a section; for the string pool, bytes.
    public static func mostInPolicy(_ section: TableSection) -> Int {
        switch section {
        case .strings: TablePoolBudget.policyBytes
        case .actors: 384
        case .scopes: 3840
        case .nameEntries: 126_976
        case .addressEntries: 130_048
        case .groupEntries: 130_304
        case .rules, .grants: 4096
        case .services, .classes, .sessions, .knownNames, .knownAddresses, .usualUpload, .paused: 0
        }
    }

    /// The most a policy's pauses put in a section.
    static func mostInPauses(_ section: TableSection) -> Int {
        switch section {
        case .strings: TablePoolBudget.pausesBytes
        case .actors, .paused: pausedActors
        default: 0
        }
    }

    /// The most any knowledge base its reader accepts puts in a section: a class for each domain. Schema 1 has no
    /// blocks of addresses.
    static func mostInKnowledgeBase(_ section: TableSection) -> Int {
        switch section {
        case .strings: TablePoolBudget.knowledgeBaseBytes
        case .services: DestinationLimits.services
        case .classes: DestinationLimits.domainsInFile
        default: 0
        }
    }

    /// The most any registry its reader accepts puts in a section: a default scope for each entry, from the preset that
    /// takes the most.
    static func mostInRegistry(_ section: TableSection) -> Int {
        switch section {
        case .strings: TablePoolBudget.registryBytes + TablePoolBudget.registryPresetsBytes
        case .actors, .scopes: RegistryLimits.entries
        case .nameEntries: RegistryLimits.entries * RegistryLimits.modelHosts
        case .addressEntries: RegistryLimits.entries * presetBlocks
        case .groupEntries: RegistryLimits.entries * presetCategories
        default: 0
        }
    }

    /// The most blocks a preset a registry may name lists: this Mac's, outbound.
    static let presetBlocks = 4

    /// The most categories a preset a registry may name lists: the Coding agent preset's.
    static let presetCategories = 3

    /// The most a section holds before any session or history: every share together.
    static func shares(_ section: TableSection) -> Int {
        mostInKnowledgeBase(section) + mostInRegistry(section) + mostInPolicy(section) + mostInPauses(section)
    }

    /// What so many records of each section take of a table.
    static func bytes(_ records: (TableSection) -> Int) -> Int {
        TableSection.allCases.reduce(0) { $0 + records($1) * $1.recordBytes }
    }

    /// The least the shares leave of the 4 MiB for sessions and history. The policy counts as its share of bytes, not
    /// as its most records of every section, which do not fit together.
    static let leftForObservedBytes = TableLimits.totalBytes - TableLimits.firstSectionOffset
        - bytes(mostInKnowledgeBase) - bytes(mostInRegistry) - bytes(mostInPauses) - policyBytes
}
