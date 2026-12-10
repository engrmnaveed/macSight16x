// SPDX-License-Identifier: Apache-2.0

/// One actor the table names: an agent by its key, an app by its team and signing identifier together, or macOS.
/// Records refer to an actor by its place in the section.
///
/// 12 bytes: kind (1 agent, 2 app, 3 macOS), 3 zero bytes, then two string references: the agent's key and 0, the
/// app's team and signing identifier, or 0 and 0 for macOS.
struct TableActor: Hashable {
    enum Kind: UInt8 {
        case agent = 1
        case app = 2
        case system = 3
    }

    let kind: Kind
    let first: UInt32
    let second: UInt32

    var order: TableOrder {
        TableOrder(first: UInt64(kind.rawValue), second: UInt64(first) << 32 | UInt64(second))
    }

    func write(to writer: inout ByteWriter) {
        writer.u8(kind.rawValue)
        writer.zeros(3)
        writer.u32(first)
        writer.u32(second)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableActor {
        guard let kind = try Kind(rawValue: reader.u8(offset)) else { throw .unknownValue(.actors) }
        guard try reader.isZero(offset + 1, 3) else { throw .paddingNotZero(.actors) }
        let first = try reader.u32(offset + 4)
        let second = try reader.u32(offset + 8)
        switch kind {
        case .agent: guard second == 0 else { throw .paddingNotZero(.actors) }
        case .app: break
        case .system: guard first == 0, second == 0 else { throw .paddingNotZero(.actors) }
        }
        return TableActor(kind: kind, first: first, second: second)
    }
}
