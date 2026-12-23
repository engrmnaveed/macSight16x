// SPDX-License-Identifier: Apache-2.0

/// DHCP for IPv4, from RFC 2131 §2 (the fixed fields), §3 (the four bytes before the options) and §4.1 (options in the
/// name fields), with each option's layout from RFC 2132 (`DHCPOptionLayout`), values sent in several parts from
/// RFC 3396, and the option that authenticates a message from RFC 3118 §2, whose value is hidden: it may be a password.
///
/// Any name or text may be an address or have one in it, so each is shown up to what may be a credential in it
/// (`SecretSearch`). The options that are not read are hidden, because they may be any of these.
///
/// A message without the four bytes is one of BOOTP, whose format DHCP takes; what follows its fixed fields is left as
/// bytes. One with them may be either (RFC 2132 §2), and is read in the same way. An option past the end of its field,
/// or of a length its value cannot have, is malformed. A list of options with no End option is read to the end of its
/// field: RFC 2131 §4.1 asks for one, and nothing is lost without it.
extension LayerDecoder {
    private static let ethernetHardware: UInt64 = 1
    private static let hardwareSize = 16

    mutating func readDHCP(_ reader: inout FieldReader) throws(LayerStop) {
        try reader.number(1, .dhcp(.operation))
        let hardwareType = try reader.number(1, .dhcp(.hardwareType))
        let hardwareLength = try reader.size(1, .dhcp(.hardwareLength))
        try reader.number(1, .dhcp(.hops))
        try reader.number(4, .dhcp(.transaction))
        try reader.number(2, .dhcp(.seconds))
        let flags = try reader.word(2)
        reader.flag(flags, 0, .dhcp(.isBroadcast))
        reader.number(flags, 1 ..< 16, .dhcp(.reserved))
        let addresses: [LayerFieldName.DHCP] = [.clientAddress, .yourAddress, .nextServer, .relayAgent]
        for address in addresses {
            try reader.address(.ipv4, .dhcp(address))
        }
        // A length past the field's own is shown as it is written, and the field whole.
        let used = min(hardwareLength, Self.hardwareSize)
        if hardwareType == Self.ethernetHardware, used == 6 {
            try reader.hardwareAddress(.dhcp(.clientHardware))
        } else {
            try reader.bytes(used, .dhcp(.clientHardware))
        }
        try reader.bytes(Self.hardwareSize - used, .dhcp(.hardwarePadding))
        try readDHCPNamesAndOptions(&reader)
    }

    /// The two name fields and the options, in the order they come.
    private mutating func readDHCPNamesAndOptions(_ reader: inout FieldReader) throws(LayerStop) {
        let outline = DHCPOutline(reader.ahead, isWhole: reader.rest.wireEnd == reader.rest.end)
        reader.hidesUnread = true
        var options = DHCPOptionReader(outline: outline, optionsLeft: optionsLeft)
        defer { optionsLeft = options.optionsLeft }

        let nameEnd = reader.offset + DHCPOutline.serverNameSize
        switch outline.serverName {
        case .name: try reader.name(DHCPOutline.serverNameSize, .dhcp(.serverName))
        case .options: try options.read(until: nameEnd, .serverNameOptions, &reader)
        // It may hold options, and one of them a password.
        case .unknown: try reader.bytes(DHCPOutline.serverNameSize, .dhcp(.serverName), isHidden: true)
        }
        let fileEnd = nameEnd + DHCPOutline.bootFileSize
        switch outline.bootFile {
        case .name: try reader.name(DHCPOutline.bootFileSize, .dhcp(.bootFile))
        case .options: try options.read(until: fileEnd, .bootFileOptions, &reader)
        case .unknown: try reader.bytes(DHCPOutline.bootFileSize, .dhcp(.bootFile), isHidden: true)
        }

        try reader.require(DHCPOutline.cookie.count)
        let wireEnd = reader.rest.wireEnd
        let end = wireEnd ?? reader.rest.end
        if reader.ahead.starts(with: DHCPOutline.cookie) {
            try reader.number(DHCPOutline.cookie.count, .dhcp(.cookie))
            try options.read(until: end, .options, &reader)
        } else {
            try reader.bytes(end - reader.offset, .dhcp(.vendorArea))
        }
        // In the first fragment of a jumbo datagram nothing says where the message ends, unless its End option does.
        guard wireEnd != nil || outline.isWhole else { throw .cutShort }
    }
}

/// Reads the options of one DHCP message, which may be in three of its fields.
private struct DHCPOptionReader {
    let outline: DHCPOutline
    /// How many more options may be read in this packet.
    var optionsLeft: Int
    /// How many more addresses and numbers may be read from the message's options.
    var valuesLeft = LayerLimits.optionValues

    /// The options of one field, which ends at `end`, and what fills it after the End option.
    mutating func read(
        until end: Int,
        _ name: LayerFieldName.DHCP,
        _ reader: inout FieldReader
    ) throws(LayerStop) {
        guard end > reader.offset else { return }
        var budget = optionsLeft
        defer { optionsLeft = budget }
        try reader.group(.dhcp(name)) { reader throws(LayerStop) in
            try reader.options(
                until: end,
                .dhcp(.option),
                notRead: .dhcp(.optionsNotRead),
                budget: &budget
            ) { reader throws(LayerStop) in
                try readOption(&reader)
            }
            try reader.bytes(end - reader.offset, .dhcp(.optionPadding))
        }
    }

    /// One option: a code of one byte, then for all but two of them a length that does not count those two bytes, then
    /// the value. Returns false for the one that ends the list.
    private mutating func readOption(_ reader: inout FieldReader) throws(LayerStop) -> Bool {
        let code = try UInt8(truncatingIfNeeded: reader.number(1, .dhcp(.optionCode)))
        if code == DHCPOptionLayout.end {
            return false
        }
        if code == DHCPOptionLayout.pad {
            // One option for all that follow one another, so that filled space takes one from the packet's share.
            let more = reader.ahead.prefix { $0 == DHCPOptionLayout.pad }.count
            try reader.bytes(more, .dhcp(.optionPadding))
            return true
        }
        let length = try reader.size(1, .dhcp(.optionLength))
        try reader.requireOption(length)
        if let layout = DHCPOptionLayout.all[code], layout == .secret || !outline.isInParts(code) {
            if layout.takes(length) {
                try readValue(layout, length, &reader)
                return true
            }
            // When the capture ends before the options do, it may be a part of a value whose other parts are not here.
            guard !outline.isWhole else { throw .malformed(.optionLength) }
        }
        try reader.bytes(length, .dhcp(.optionData))
        return true
    }

    /// An option's value, whose length has been checked.
    private mutating func readValue(
        _ layout: DHCPOptionLayout,
        _ length: Int,
        _ reader: inout FieldReader
    ) throws(LayerStop) {
        switch layout {
        case let .address(name), let .addresses(name, _), let .addressesOrNone(name):
            try readList(length, each: 4, &reader) { reader throws(LayerStop) in
                try reader.address(.ipv4, .dhcp(name))
            }
        case let .number(name, bytes), let .numbers(name, bytes):
            try readList(length, each: bytes, &reader) { reader throws(LayerStop) in
                try reader.number(bytes, .dhcp(name))
            }
        case let .text(name):
            try reader.textWithoutFinalZeros(length, .dhcp(name))
        case .identifier:
            let type = try reader.number(1, .dhcp(.clientIdentifierType))
            if type == 1, length == 7 {
                try reader.hardwareAddress(.dhcp(.clientIdentifier))
            } else {
                try reader.bytes(length - 1, .dhcp(.clientIdentifier))
            }
        case let .bytes(name):
            try reader.bytes(length, .dhcp(name))
        case .secret:
            try reader.bytes(length, .dhcp(.authentication), isHidden: true)
        }
    }

    /// The values of an option, each read by `one` and taking one from the message's share.
    private mutating func readList(
        _ length: Int,
        each size: Int,
        _ reader: inout FieldReader,
        _ one: (inout FieldReader) throws(LayerStop) -> Void
    ) throws(LayerStop) {
        let count = min(length / size, valuesLeft)
        valuesLeft -= count
        for _ in 0 ..< count {
            try one(&reader)
        }
        try reader.bytes(length - count * size, .dhcp(.optionsNotRead))
    }
}

private extension FieldReader {
    /// A name in a field of `count` bytes, which a zero ends when it is shorter (RFC 2131 §2).
    mutating func name(_ count: Int, _ name: LayerFieldName) throws(LayerStop) {
        try require(count)
        let used = ahead.prefix(count).prefix { $0 != 0 }.count
        try text(used, of: count, name)
    }

    /// The text of an option, without the zeros that end it (RFC 2132 §2).
    mutating func textWithoutFinalZeros(_ count: Int, _ name: LayerFieldName) throws(LayerStop) {
        try require(count)
        let used = ahead.prefix(count).lastIndex { $0 != 0 }.map { $0 + 1 - offset } ?? 0
        try text(used, of: count, name)
    }

    /// The text in the first `used` of `count` bytes that are here, up to what may be a credential in it, and what
    /// fills the others. It may be an address without its `//`, as a server's name is.
    private mutating func text(_ used: Int, of count: Int, _ name: LayerFieldName) throws(LayerStop) {
        let secret = SecretSearch.secret(in: ahead.prefix(used), startsWithUserName: true)
        try text(
            until: offset + used,
            name,
            hidden: secret.map { HiddenRest(start: $0.start, name: .dhcp(.hiddenText)) }
        )
        try bytes(count - used, .dhcp(.textPadding))
    }
}
