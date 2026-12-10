// SPDX-License-Identifier: Apache-2.0

import SightNet

/// What every entry carries besides its target: the verdict of its list or rule, its direction, its ports, and what
/// it may match on. The last follows from the verdict (`EntryEffect`, `MatchUse`) and is written out so the table
/// states it.
///
/// Four bytes of every entry record: verdict, direction, flags, and later the lowest and highest port. Flags: bit 0,
/// the entry has a port range; bits 1 to 3 are set together for an entry that notes, holds or stops, and clear for
/// one that passes: bit 1, a name the program claimed may match it; bit 2, an IPv4 address read out of a NAT64
/// address may match it; bit 3, a remote address, port or direction that is not known may match it. Such matches are
/// unconfirmed (policy-engine §2, §3.1). The other bits are zero.
struct TableEntryTerms: Hashable {
    let verdict: Verdict
    let direction: Direction
    let ports: PortRange?

    static let portsFlag: UInt8 = 1
    static let claimedNamesFlag: UInt8 = 2
    static let nat64Flag: UInt8 = 4
    static let unknownFactsFlag: UInt8 = 8

    /// What an entry that gives `verdict` may match on, as flag bits: everything unconfirmed when it tightens,
    /// nothing unconfirmed when it loosens.
    static func matchFlags(_ verdict: Verdict) -> UInt8 {
        switch EntryEffect(verdict) {
        case .tightens: claimedNamesFlag | nat64Flag | unknownFactsFlag
        case .loosens: 0
        }
    }

    var flags: UInt8 {
        (ports == nil ? 0 : Self.portsFlag) | Self.matchFlags(verdict)
    }

    /// The words the terms add to an entry's order: direction, whether it has ports, and the ports.
    var words: (UInt64, UInt64) {
        (
            UInt64(direction.tableCode) << 8 | (ports == nil ? 0 : 1),
            UInt64(ports?.lowest ?? 0) << 16 | UInt64(ports?.highest ?? 0)
        )
    }

    func writeHead(to writer: inout ByteWriter) {
        writer.u8(verdict.tableCode)
        writer.u8(direction.tableCode)
        writer.u8(flags)
    }

    func writePorts(to writer: inout ByteWriter) {
        writer.u16(ports?.lowest ?? 0)
        writer.u16(ports?.highest ?? 0)
    }

    /// Reads the verdict, direction and flags at `head` and the ports at `ports`.
    static func read(
        _ reader: ByteReader,
        head: Int,
        ports portsOffset: Int,
        section: TableSection
    ) throws(TableRefusal) -> TableEntryTerms {
        guard let verdict = try Verdict(tableCode: reader.u8(head)),
              let direction = try Direction(tableCode: reader.u8(head + 1))
        else { throw .unknownValue(section) }
        let flags = try reader.u8(head + 2)
        let matchBits = claimedNamesFlag | nat64Flag | unknownFactsFlag
        guard flags & ~(portsFlag | matchBits) == 0 else { throw .unknownValue(section) }
        // What the entry may match on is written out, and must be what its verdict says.
        guard flags & matchBits == matchFlags(verdict) else { throw .entryNotOfItsList(section) }
        var ports: PortRange?
        if flags & portsFlag != 0 {
            let lowest = try reader.u16(portsOffset)
            let highest = try reader.u16(portsOffset + 2)
            guard let range = try? PortRange(lowest, highest) else { throw .portsNotValid(section) }
            ports = range
        } else {
            guard try reader.isZero(portsOffset, 4) else { throw .paddingNotZero(section) }
        }
        return TableEntryTerms(verdict: verdict, direction: direction, ports: ports)
    }
}

/// An entry on a domain or a host name.
///
/// 12 bytes: the name's string reference, kind (1 a domain and every name under it, 2 the host alone), verdict,
/// direction, flags, lowest and highest port. Sorted within its list by name, kind, direction and ports.
struct TableNameEntry: Hashable {
    enum Kind: UInt8 {
        case domain = 1
        case host = 2
    }

    let name: UInt32
    let kind: Kind
    let terms: TableEntryTerms

    var order: TableOrder {
        TableOrder(first: UInt64(name), second: UInt64(kind.rawValue), third: terms.words.0, fourth: terms.words.1)
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(name)
        writer.u8(kind.rawValue)
        terms.writeHead(to: &writer)
        terms.writePorts(to: &writer)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableNameEntry {
        let name = try reader.u32(offset)
        guard let kind = try Kind(rawValue: reader.u8(offset + 4)) else { throw .unknownValue(.nameEntries) }
        let terms = try TableEntryTerms.read(reader, head: offset + 5, ports: offset + 8, section: .nameEntries)
        return TableNameEntry(name: name, kind: kind, terms: terms)
    }
}

/// An entry on a block of addresses; one address is a block of its full length.
///
/// 28 bytes: family (4 or 6), length, verdict, direction, flags, a zero byte, lowest and highest port, 2 zero bytes,
/// then the prefix in 16 bytes. Sorted within its list by family, prefix, length, direction and ports.
struct TableAddressEntry: Hashable {
    let block: TableBlock
    let terms: TableEntryTerms

    var order: TableOrder {
        block.order(after: 0, then: terms.words)
    }

    func write(to writer: inout ByteWriter) {
        writer.u8(block.family.tableCode)
        writer.u8(block.length)
        terms.writeHead(to: &writer)
        writer.u8(0)
        terms.writePorts(to: &writer)
        writer.zeros(2)
        writer.address(block.prefix)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableAddressEntry {
        guard let family = try InternetAddress.Family(tableCode: reader.u8(offset)) else {
            throw .unknownValue(.addressEntries)
        }
        let length = try reader.u8(offset + 1)
        let terms = try TableEntryTerms.read(reader, head: offset + 2, ports: offset + 6, section: .addressEntries)
        guard try reader.u8(offset + 5) == 0, try reader.isZero(offset + 10, 2) else {
            throw .paddingNotZero(.addressEntries)
        }
        guard let prefix = try reader.address(offset + 12, family: family),
              let block = TableBlock(family: family, length: length, prefix: prefix)
        else { throw .addressNotValid(.addressEntries) }
        return TableAddressEntry(block: block, terms: terms)
    }
}

/// An entry on a group of destinations: anywhere, every service of a category, or one service. A category or a
/// service is matched through the class records of its services, never through a shared domain.
///
/// 12 bytes: the category's or service's string reference (0 for anywhere), kind (1 anywhere, 2 a category,
/// 3 a service), verdict, direction, flags, lowest and highest port. Sorted within its list by kind, key, direction
/// and ports.
struct TableGroupEntry: Hashable {
    enum Kind: UInt8 {
        case anywhere = 1
        case category = 2
        case service = 3
    }

    let kind: Kind
    let key: UInt32
    let terms: TableEntryTerms

    var order: TableOrder {
        TableOrder(first: UInt64(kind.rawValue), second: UInt64(key), third: terms.words.0, fourth: terms.words.1)
    }

    func write(to writer: inout ByteWriter) {
        writer.u32(key)
        writer.u8(kind.rawValue)
        terms.writeHead(to: &writer)
        terms.writePorts(to: &writer)
    }

    static func read(_ reader: ByteReader, at offset: Int) throws(TableRefusal) -> TableGroupEntry {
        let key = try reader.u32(offset)
        guard let kind = try Kind(rawValue: reader.u8(offset + 4)) else { throw .unknownValue(.groupEntries) }
        let terms = try TableEntryTerms.read(reader, head: offset + 5, ports: offset + 8, section: .groupEntries)
        guard kind != .anywhere || key == 0 else { throw .paddingNotZero(.groupEntries) }
        return TableGroupEntry(kind: kind, key: key, terms: terms)
    }
}
