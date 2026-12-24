// SPDX-License-Identifier: Apache-2.0

/// The group a place of a session's page stands in (B7's "Talked to"): one of the ledger's own, or "Not named yet" for
/// an address no source could give a name of.
///
/// **An address that has no name is one of two things.** Where its source gives names and gave none for this one, Sight
/// looked and does not recognize it: that is "Unrecognized", as in the ledger. Where its source gives no names, as
/// while Sight only looked at the connections there were, nothing was looked up, and "Unrecognized" would say that
/// Sight had tried. Those stand together under the copy guide's "Not named yet", said once and not beside each.
///
/// This is for a day of which some source has names. Where none has, every place is an address, a port of this Mac or
/// not kept, and the page has no groups at all (`DayKnowledge.names`).
public enum SessionGroup: Sendable, Hashable {
    /// A group of the ledger's.
    case ledger(LedgerGroup)
    /// Addresses for which no source gives names.
    case notNamed

    /// Every group, in the order of the page: the ledger's, with "Not named yet" just before "Unrecognized".
    public static let allCases: [SessionGroup] = LedgerGroup.allCases.flatMap { group -> [SessionGroup] in
        group == .unrecognized ? [.notNamed, .ledger(group)] : [.ledger(group)]
    }

    /// The group of a place in a session's ledger.
    public init(_ entry: LedgerEntry) {
        let group = LedgerGroup(entry)
        self = group == .unrecognized && entry.destination.isNotNamedYet ? .notNamed : .ledger(group)
    }

    /// The group's name: "Model providers", "Not named yet", "Unrecognized".
    public var title: String {
        switch self {
        case let .ledger(group): group.title
        case .notNamed: RowKey.notNamedYet.text()
        }
    }
}

extension Destination {
    /// Whether it is an address no source gives names for.
    var isNotNamedYet: Bool {
        guard case .address(_, .notCovered) = naming else { return false }
        return true
    }
}
