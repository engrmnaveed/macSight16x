// SPDX-License-Identifier: Apache-2.0

import SightNet

/// The lengths a set of blocks has, each once, so that the blocks that hold an address are found by one search for
/// each length: at most 33 for IPv4 and 129 for IPv6.
struct BlockLengths {
    private let ipv4: [UInt8]
    private let ipv6: [UInt8]

    init(_ blocks: some Sequence<TableBlock>) {
        var ipv4: Set<UInt8> = []
        var ipv6: Set<UInt8> = []
        for block in blocks {
            switch block.family {
            case .ipv4: ipv4.insert(block.length)
            case .ipv6: ipv6.insert(block.length)
            }
        }
        self.ipv4 = ipv4.sorted(by: >)
        self.ipv6 = ipv6.sorted(by: >)
    }

    /// The lengths of the blocks of a family, longest first.
    func lengths(_ family: InternetAddress.Family) -> [UInt8] {
        switch family {
        case .ipv4: ipv4
        case .ipv6: ipv6
        }
    }
}
