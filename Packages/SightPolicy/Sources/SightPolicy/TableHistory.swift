// SPDX-License-Identifier: Apache-2.0

import SightNet

/// A service or a name that an actor, or this Mac as a whole, has already reached: what the signals "new for this
/// actor" and "new for this Mac" read (policy-engine §4, §8.2). The app gives what it has seen; the compiler keeps the
/// registrable domain of each name, so the table holds no host an app reached unless the name has no registrable
/// domain, a public suffix lies beneath its registrable domain or the name is on a domain many customers share (whose
/// record would otherwise cover other customers' names), or the suffix list was not known.
///
/// 12 bytes: the actor's place, or `TableLimits.wholeMac` for this Mac; kind (1 a service; 2 a registrable domain,
/// which covers every name under it; 3 an exact host, which covers only itself); 3 zero bytes; the string reference
/// of the service's key or of the name. Sorted by actor, kind and string.
struct TableKnownName: Hashable {
    enum Kind: UInt8 {
        /// A service of the knowledge base.
        case service = 1
        /// A registrable domain, which covers every name under it.
        case registrableDomain = 2
        /// One host name, which covers only itself: a name with no registrable domain, a name whose registrable
        /// domain has a public suffix beneath it (`s3.amazonaws.com` beneath `amazonaws.com`), a name on a domain many
        /// customers share, or any name while the suffix list is not known.
        case host = 3
    }

    let actor: UInt32
    let kind: Kind
    let string: UInt32

    var order: TableOrder {
        TableOrder(first: UInt64(actor), second: UInt64(kind.rawValue), third: UInt64(string))
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(actor)
        writer.u8(kind.rawValue)
        writer.zeros(3)
        writer.u32(string)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableKnownName {
        guard let kind = try Kind(rawValue: reader.u8(offset + 4)) else { throw .unknownValue(.knownNames) }
        guard try reader.isZero(offset + 5, 3) else { throw .paddingNotZero(.knownNames) }
        return try TableKnownName(actor: reader.u32(offset), kind: kind, string: reader.u32(offset + 8))
    }
}

/// An address that an actor, or this Mac as a whole, has already reached. An IPv4-mapped address is held as its IPv4
/// address.
///
/// 24 bytes: the actor's place, or `TableLimits.wholeMac` for this Mac; the address's family (4 or 6); 3 zero bytes;
/// the address in 16 bytes. Sorted by actor, family and address.
struct TableKnownAddress: Hashable {
    let actor: UInt32
    let address: PolicyAddress

    var order: TableOrder {
        TableOrder(
            first: UInt64(actor),
            second: UInt64(address.family.tableCode),
            third: address.high,
            fourth: address.low
        )
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(actor)
        writer.u8(address.family.tableCode)
        writer.zeros(3)
        writer.address(address)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableKnownAddress {
        guard let family = try InternetAddress.Family(tableCode: reader.u8(offset + 4)) else {
            throw .unknownValue(.knownAddresses)
        }
        guard try reader.isZero(offset + 5, 3) else { throw .paddingNotZero(.knownAddresses) }
        guard let address = try reader.address(offset + 8, family: family), address.isCanonical else {
            throw .addressNotValid(.knownAddresses)
        }
        return try TableKnownAddress(actor: reader.u32(offset), address: address)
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
