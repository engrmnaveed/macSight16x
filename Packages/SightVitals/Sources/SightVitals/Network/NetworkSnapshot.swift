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

    /// Makes a snapshot from the counters and each interface's kind. The counted set is unknown while any interface's
    /// kind is.
    init(interfaces: [NetworkInterfaceCounters], kinds: [ObservedString: Observed<NetworkInterfaceKind>]) {
        self.interfaces = interfaces
        var counted: Set<ObservedString> = []
        for interface in interfaces {
            guard case let .known(kind) = kinds[interface.name] else {
                self.counted = .unknown(.notReported)
                return
            }
            if kind.countsTowardTotals {
                counted.insert(interface.name)
            }
        }
        self.counted = .known(counted)
    }
}
