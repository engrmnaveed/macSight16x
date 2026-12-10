// SPDX-License-Identifier: Apache-2.0

import SightNet

/// One service of the knowledge base, as the table holds it: its key, its category, how it counts in the score, and
/// the ports it uses besides 80 and 443. Class records refer to a service by its place in the section.
///
/// 28 bytes: the key's and the category's string references, the scoring bits (`DestinationClasses.Scoring`), the
/// number of port ranges (0 to 4), 2 zero bytes, then four slots of lowest and highest port, the unused ones zero.
struct TableService: Hashable {
    let key: UInt32
    let category: UInt32
    let scoring: UInt8
    let ports: [PortRange]

    var order: TableOrder {
        TableOrder(first: UInt64(key))
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(key)
        writer.u32(category)
        writer.u8(scoring)
        writer.u8(UInt8(ports.count))
        writer.zeros(2)
        for slot in 0 ..< TableLimits.portRangesPerService {
            if slot < ports.count {
                writer.u16(ports[slot].lowest)
                writer.u16(ports[slot].highest)
            } else {
                writer.zeros(4)
            }
        }
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableService {
        let key = try reader.u32(offset)
        let category = try reader.u32(offset + 4)
        let scoring = try reader.u8(offset + 8)
        guard scoring & ~DestinationClasses.Scoring.known.rawValue == 0 else { throw .unknownValue(.services) }
        let count = try Int(reader.u8(offset + 9))
        guard count <= TableLimits.portRangesPerService else { throw .unknownValue(.services) }
        guard try reader.isZero(offset + 10, 2), try reader.isZero(offset + 12 + count * 4, 16 - count * 4) else {
            throw .paddingNotZero(.services)
        }
        var ports: [PortRange] = []
        for slot in 0 ..< count {
            let lowest = try reader.u16(offset + 12 + slot * 4)
            let highest = try reader.u16(offset + 14 + slot * 4)
            guard let range = try? PortRange(lowest, highest) else { throw .portsNotValid(.services) }
            // Each range once, sorted, as the compiler writes them.
            if let last = ports.last {
                guard (last.lowest, last.highest) < (range.lowest, range.highest) else {
                    throw .portsNotValid(.services)
                }
            }
            ports.append(range)
        }
        return TableService(key: key, category: category, scoring: scoring, ports: ports)
    }
}

/// One domain or block of the knowledge base and the service it belongs to: what scoring reads, and what an entry for
/// a category or a service is matched through.
///
/// 28 bytes: kind (1 name, 2 block), flags (bit 0: a shared domain), family (4 or 6; 0 for a name), length, the
/// service's place, the name's string reference (0 for a block), then the block's prefix in 16 bytes (zero for a
/// name).
struct TableClass: Hashable {
    enum Pattern: Hashable {
        /// A domain and every name under it. A shared domain names its service but never widens a scope.
        case name(UInt32, shared: Bool)
        /// A block of addresses.
        case block(TableBlock)
    }

    let pattern: Pattern
    let service: UInt32

    static let sharedFlag: UInt8 = 1

    var order: TableOrder {
        switch pattern {
        case let .name(name, _):
            TableOrder(first: 1, second: UInt64(name))
        case let .block(block):
            block.order(after: 2)
        }
    }

    func write(to writer: inout ByteWriter) {
        switch pattern {
        case let .name(name, shared):
            writer.u8(1)
            writer.u8(shared ? Self.sharedFlag : 0)
            writer.zeros(2)
            writer.u32(service)
            writer.u32(name)
            writer.zeros(16)
        case let .block(block):
            writer.u8(2)
            writer.u8(0)
            writer.u8(block.family.tableCode)
            writer.u8(block.length)
            writer.u32(service)
            writer.u32(0)
            writer.address(block.prefix)
        }
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableClass {
        let kind = try reader.u8(offset)
        let flags = try reader.u8(offset + 1)
        let service = try reader.u32(offset + 4)
        switch kind {
        case 1:
            guard flags & ~sharedFlag == 0 else { throw .unknownValue(.classes) }
            guard try reader.isZero(offset + 2, 2), try reader.isZero(offset + 12, 16) else {
                throw .paddingNotZero(.classes)
            }
            return try TableClass(
                pattern: .name(reader.u32(offset + 8), shared: flags & sharedFlag != 0),
                service: service
            )
        case 2:
            guard flags == 0 else { throw .unknownValue(.classes) }
            guard try reader.isZero(offset + 8, 4) else { throw .paddingNotZero(.classes) }
            guard let family = try InternetAddress.Family(tableCode: reader.u8(offset + 2)) else {
                throw .unknownValue(.classes)
            }
            let length = try reader.u8(offset + 3)
            guard let prefix = try reader.address(offset + 12, family: family),
                  let block = TableBlock(family: family, length: length, prefix: prefix)
            else { throw .addressNotValid(.classes) }
            return TableClass(pattern: .block(block), service: service)
        default:
            throw .unknownValue(.classes)
        }
    }
}
