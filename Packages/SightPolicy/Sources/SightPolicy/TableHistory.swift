// SPDX-License-Identifier: Apache-2.0

import SightNet

/// One destination an actor, or this Mac as a whole, has already reached: what the signals "new for this actor" and
/// "new for this Mac" read (policy-engine §4). The app compiles it in; the filter keeps no history of its own.
///
/// 24 bytes: the actor's place, or `TableLimits.wholeMac` for this Mac; kind (1 a service, 2 a host name, 3 an
/// address); the address's family (0 otherwise); 2 zero bytes; then 16 bytes: the service's or name's string
/// reference in the first 4 and zeros, or the address. Sorted by actor, kind and value.
struct TableKnown: Hashable {
    enum Destination: Hashable {
        case service(UInt32)
        case name(UInt32)
        case address(PolicyAddress)
    }

    let actor: UInt32
    let destination: Destination

    var order: TableOrder {
        switch destination {
        case let .service(key): TableOrder(first: UInt64(actor), second: 1, third: UInt64(key))
        case let .name(name): TableOrder(first: UInt64(actor), second: 2, third: UInt64(name))
        case let .address(address):
            TableOrder(
                first: UInt64(actor),
                second: 3,
                third: UInt64(address.family.tableCode),
                fourth: address.high,
                fifth: address.low
            )
        }
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(actor)
        switch destination {
        case let .service(key):
            writer.u8(1)
            writer.zeros(3)
            writer.u32(key)
            writer.zeros(12)
        case let .name(name):
            writer.u8(2)
            writer.zeros(3)
            writer.u32(name)
            writer.zeros(12)
        case let .address(address):
            writer.u8(3)
            writer.u8(address.family.tableCode)
            writer.zeros(2)
            writer.address(address)
        }
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableKnown {
        let actor = try reader.u32(offset)
        guard try reader.isZero(offset + 6, 2) else { throw .paddingNotZero(.known) }
        let kind = try reader.u8(offset + 4)
        switch kind {
        case 1, 2:
            guard try reader.u8(offset + 5) == 0, try reader.isZero(offset + 12, 12) else {
                throw .paddingNotZero(.known)
            }
            let place = try reader.u32(offset + 8)
            return TableKnown(actor: actor, destination: kind == 1 ? .service(place) : .name(place))
        case 3:
            guard let family = try InternetAddress.Family(tableCode: reader.u8(offset + 5)) else {
                throw .unknownValue(.known)
            }
            guard let address = try reader.address(offset + 8, family: family), address.isCanonical else {
                throw .addressNotValid(.known)
            }
            return TableKnown(actor: actor, destination: .address(address))
        default:
            throw .unknownValue(.known)
        }
    }
}

/// How much an actor usually uploads to a new destination, in bytes: what the upload signal compares with (M3-17).
///
/// 16 bytes: the actor's place, 4 zero bytes, the bytes. Sorted by actor.
struct TableUsualUpload: Hashable {
    let actor: UInt32
    let bytes: UInt64

    var order: TableOrder {
        TableOrder(first: UInt64(actor))
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(actor)
        writer.zeros(4)
        writer.u64(bytes)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableUsualUpload {
        guard try reader.isZero(offset + 4, 4) else { throw .paddingNotZero(.usualUpload) }
        return try TableUsualUpload(actor: reader.u32(offset), bytes: reader.u64(offset + 8))
    }
}
