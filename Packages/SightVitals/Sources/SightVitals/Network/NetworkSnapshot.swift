// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one read of the network source saw: every interface's counters, and which of them count toward the totals.
struct NetworkSnapshot: Sendable, Equatable {
    /// Every interface present, in the order the interface MIB listed them.
    let interfaces: [NetworkInterfaceCounters]

    /// The names of the interfaces that count toward the totals, or unknown when their kinds could not be read.
    let counted: Observed<Set<ObservedString>>

    /// Makes a snapshot from its parts.
    init(interfaces: [NetworkInterfaceCounters], counted: Observed<Set<ObservedString>>) {
        self.interfaces = interfaces
        self.counted = counted
    }

    /// Makes a snapshot from the counters and System Configuration's kinds by name.
    init(interfaces: [NetworkInterfaceCounters], listed: Observed<[ObservedString: NetworkInterfaceKind]>) {
        self.interfaces = interfaces
        counted = listed.map { listed in
            Set(
                interfaces
                    .filter { NetworkInterfaceKind(listed: listed[$0.name], linkType: $0.linkType).countsTowardTotals }
                    .map(\.name)
            )
        }
    }
}
