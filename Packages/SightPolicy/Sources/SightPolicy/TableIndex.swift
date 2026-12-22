// SPDX-License-Identifier: Apache-2.0

import SightNet

/// What a table is looked up by beyond its own order, worked out once from it. The table's sections are in order, so
/// most lookups are a binary search and need nothing kept.
struct TableIndex {
    /// The lengths of the IPv4 blocks the classes hold, each once, longest first.
    let ipv4Lengths: [UInt8]

    /// The lengths of the IPv6 blocks the classes hold, each once, longest first.
    let ipv6Lengths: [UInt8]

    init(_ table: DecisionTable) {
        var ipv4: Set<UInt8> = []
        var ipv6: Set<UInt8> = []
        for item in table.classes {
            guard case let .block(block) = item.pattern else { continue }
            switch block.family {
            case .ipv4: ipv4.insert(block.length)
            case .ipv6: ipv6.insert(block.length)
            }
        }
        ipv4Lengths = ipv4.sorted(by: >)
        ipv6Lengths = ipv6.sorted(by: >)
    }

    /// The lengths of the blocks the classes hold for a family, longest first.
    func classLengths(_ family: InternetAddress.Family) -> [UInt8] {
        switch family {
        case .ipv4: ipv4Lengths
        case .ipv6: ipv6Lengths
        }
    }
}
