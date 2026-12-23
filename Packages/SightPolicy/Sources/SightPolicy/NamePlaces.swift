// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Where a host name a flow gave stands in a table's string pool: the places of the name and of each domain above it
/// that the pool holds. Every record that names a host names it by its place, so two places are compared, never two
/// names.
struct NamePlaces: Equatable {
    /// The places the pool has for the domains the name is, or is under, that have at most
    /// `HostName.maximumListedLabels` labels: the shortest first and the name itself last.
    var domains: [UInt32] = []

    /// The place of the name itself, if the pool holds it. A name of more labels than that has none.
    var name: UInt32?

    /// Whether the pool could hold the name itself. If not, that it does not says nothing of whether the host was
    /// reached before.
    var isListable = true
}

extension TablePool {
    /// The number of host names, which come before every other kind of string.
    var nameCount: Int {
        TableSearch.first(in: 0 ..< count) { kind($0) == .name }
    }

    /// The place of a key, a team or a signing identifier, or `nil` if the pool does not hold it.
    func place(of wanted: TableString.Kind, _ text: String) -> UInt32? {
        let place = TableSearch.first(in: 0 ..< count) {
            TableString.precedes(kind($0), bytes($0), wanted, text.utf8)
        }
        guard place < count, kind(place) == wanted, bytes(place).elementsEqual(text.utf8) else { return nil }
        return UInt32(place)
    }

    /// Finds a name and each domain above it.
    ///
    /// Names are held with their labels reversed and in order, so every name under a domain stands in one run after it.
    /// The walk goes from the name's last label inward and narrows that run with each label. It stops at the first
    /// label nothing in the pool goes on with, and compares only bytes it has not compared yet, so a long name costs no
    /// more than the names the pool holds call for.
    ///
    /// It reads the last 16 labels at most, since no list can hold a longer name (`HostName.maximumListedLabels`): so
    /// every domain an entry names is found, and a longer name is found by those domains only, never as itself.
    func places(of name: HostName) -> NamePlaces {
        let wanted = TableString.reversedLabels(name.untrustedBytes)
        let dot = UInt8(ascii: ".")
        var found = NamePlaces(isListable: name.isListable)
        // Every string of `run` starts with the first `start` bytes of the name, the dot after its last label included.
        var run = 0 ..< nameCount
        var start = 0
        for _ in 0 ..< HostName.maximumListedLabels {
            let end = wanted[start...].firstIndex(of: dot) ?? wanted.count
            let place = TableSearch.first(in: run) { order($0, wanted, start ..< end) == .before }
            if place < run.upperBound, order(place, wanted, start ..< end) == .same {
                found.domains.append(UInt32(place))
                if end == wanted.count {
                    found.name = UInt32(place)
                }
            }
            guard end < wanted.count else { break }
            let first = TableSearch.near(place, below: run.upperBound) {
                order($0, wanted, start ..< end + 1) == .before
            }
            let last = TableSearch.first(in: first ..< run.upperBound) {
                order($0, wanted, start ..< end + 1) != .after
            }
            guard first < last else { break }
            run = first ..< last
            start = end + 1
        }
        return found
    }

    /// How a string of the pool stands to a part of a name.
    private enum Order {
        case before
        case same
        /// It starts with the part and goes on.
        case under
        case after
    }

    /// Compares the string at `place` with one part of a name, whose earlier bytes it is known to start with. It
    /// copies nothing.
    private func order(_ place: Int, _ name: [UInt8], _ part: Range<Int>) -> Order {
        let held = bounds(place)
        for index in part {
            let byte = held.lowerBound + index
            guard byte < held.upperBound else { return .before }
            if run[byte] != name[index] {
                return run[byte] < name[index] ? .before : .after
            }
        }
        return held.count == part.upperBound ? .same : .under
    }
}
