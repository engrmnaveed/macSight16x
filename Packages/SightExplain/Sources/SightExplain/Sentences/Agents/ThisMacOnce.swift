// SPDX-License-Identifier: Apache-2.0

import SightCore

extension Array {
    /// The places of a day of addresses alone (`DayKnowledge.isOfAddressesAlone`) with one of this Mac's ports for all
    /// that would say the same, the first in the order given, and one more for each name the knowledge base has for
    /// one: a row there does not say its port, so the rows would have the same words.
    func withThisMacOnce(_ entry: (Element) -> LedgerEntry) -> [Element] {
        var names: [ServiceName?] = []
        return filter { place in
            guard case let .thisMac(name, _) = entry(place).destination.naming else { return true }
            guard !names.contains(name) else { return false }
            names.append(name)
            return true
        }
    }
}
