// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightNet

/// How the decision table's string pool, 1 MiB for the whole table, is divided between the inputs that put strings into
/// it (policy-engine §8.5), so that inputs which were each accepted always fit in it together and a pause always has
/// room.
///
/// Each input is counted alone, where it is accepted, each of its strings once by kind and bytes, at its bytes and two
/// more. The pool keeps a string once whichever inputs name it, so it never holds more than the shares add up to. The
/// sessions the app knows and what each actor has already reached have no share: they take what is left, and what does
/// not fit is left out (`ObservedFit`). `TableBudget` divides every other section and the table's 4 MiB.
public enum TablePoolBudget {
    /// The most bytes a policy's scopes, rules and grants may cost the pool: 416 KiB. `AdmittedPolicy` checks it.
    ///
    /// From the first release it may be raised and never lowered, so that a policy an older version admitted is
    /// always admitted.
    public static let policyBytes = 425_984

    /// The most bytes a policy's paused actors may cost the pool: 32 KiB. `AdmittedPolicy` checks it.
    ///
    /// It holds every agent and bot a registry can list, at the longest keys, and 59 apps at the longest names beside
    /// them. Pausing every agent at once and pausing macOS name no string and cost nothing. Like the policy's share,
    /// it may be raised and never lowered.
    public static let pausesBytes = 32768

    /// The knowledge base's share, which its reader checks.
    static let knowledgeBaseBytes = DestinationLimits.tablePoolBytes

    /// The registry's share, which its reader checks.
    static let registryBytes = RegistryLimits.tablePoolBytes

    /// What the presets a registry may name add beside its own strings: the Coding agent preset's three categories.
    static let registryPresetsBytes = 49

    /// The most the pool holds before any session or history: every share together.
    static let sharesBytes = knowledgeBaseBytes + registryBytes + registryPresetsBytes + policyBytes + pausesBytes

    /// The least the shares leave of the pool for sessions and history.
    static let leftForObservedBytes = TableSection.strings.maximumCount - sharesBytes

    /// The bytes the pool adds to each string it holds: its kind and its length.
    static let bytesPerString = 2

    /// What a set of strings costs the pool.
    static func cost(_ strings: Set<TableString>) -> Int {
        strings.reduce(0) { $0 + $1.bytes.count + bytesPerString }
    }
}
