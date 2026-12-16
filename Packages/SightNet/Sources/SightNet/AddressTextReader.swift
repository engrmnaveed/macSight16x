// SPDX-License-Identifier: Apache-2.0

/// The one strict reader of address text (`AddressPrefix(text:)`). It reads the text's UTF-8 bytes once from the left,
/// after a length check, so its work is bounded by `AddressPrefix.maximumTextBytes`; it builds no pattern and asks the
/// system nothing. Written from RFC 791's dotted decimal and RFC 4291 §2.2, not from any other reader's code.
enum AddressTextReader {
    static let colon = UInt8(ascii: ":")
    static let dot = UInt8(ascii: ".")
    static let slash = UInt8(ascii: "/")
    static let zero = UInt8(ascii: "0")

    static func prefix(_ text: String) throws(AddressTextRefusal) -> AddressPrefix {
        let utf8 = text.utf8
        guard !utf8.isEmpty else { throw .empty }
        guard utf8.count <= AddressPrefix.maximumTextBytes else { throw .tooLong }
        let bytes = Array(utf8)[...]
        if bytes.contains(UInt8(ascii: "[")) || bytes.contains(UInt8(ascii: "]")) {
            throw .brackets
        }
        guard !bytes.contains(UInt8(ascii: "%")) else { throw .zone }
        let slashIndex = bytes.firstIndex(of: slash)
        let address = try address(bytes[..<(slashIndex ?? bytes.endIndex)])
        guard let slashIndex else {
            return AddressPrefix(checked: address, length: address.family.width)
        }
        let length = try length(bytes[(slashIndex + 1)...], width: address.family.width)
        let cleared = address.cleared(past: length)
        guard cleared == address else {
            throw .bitsPastPrefix(AddressPrefix(checked: cleared, length: length))
        }
        return AddressPrefix(checked: address, length: length)
    }

    /// An IPv4 or IPv6 address with nothing after it.
    static func address(_ bytes: ArraySlice<UInt8>) throws(AddressTextRefusal) -> InternetAddress {
        guard let firstColon = bytes.firstIndex(of: colon) else {
            return try make(ipv4(bytes))
        }
        // A dot before the first colon cannot start an IPv6 address, whose IPv4 tail comes last: it is an IPv4
        // address and a port, or nothing.
        if bytes[..<firstColon].contains(dot) {
            _ = try ipv4(bytes[..<firstColon])
            let port = bytes[(firstColon + 1)...]
            guard !port.isEmpty, port.allSatisfy(isDigit) else { throw .notAnAddress }
            throw .port
        }
        return try make(ipv6(bytes))
    }

    static func make(_ octets: [UInt8]) throws(AddressTextRefusal) -> InternetAddress {
        guard let address = InternetAddress(octets: octets) else { throw .notAnAddress }
        return address
    }

    /// Four decimal parts, 0 to 255, separated by dots.
    static func ipv4(_ bytes: ArraySlice<UInt8>) throws(AddressTextRefusal) -> [UInt8] {
        // Four parts or nothing: `127.1` and `2130706433` are other readers' shorthand, never read here.
        guard bytes.count(where: { $0 == dot }) == 3 else { throw .notAnAddress }
        var parts: [UInt8] = []
        var start = bytes.startIndex
        while parts.count < 4 {
            let end = bytes[start...].firstIndex(of: dot) ?? bytes.endIndex
            try parts.append(ipv4Part(bytes[start ..< end]))
            start = end + 1
        }
        return parts
    }

    /// One decimal part of an IPv4 address: one to three digits, no zero before the others, at most 255.
    static func ipv4Part(_ part: ArraySlice<UInt8>) throws(AddressTextRefusal) -> UInt8 {
        guard !part.isEmpty, part.allSatisfy(isDigit) else { throw .notAnAddress }
        guard part.count == 1 || part.first != zero else { throw .leadingZero }
        guard part.count <= 3 else { throw .partOutOfRange }
        let value = part.reduce(0) { $0 * 10 + Int($1 - zero) }
        guard value <= 255 else { throw .partOutOfRange }
        return UInt8(value)
    }

    /// Eight groups of one to four hex digits, or fewer around one `::` that stands for one or more zero groups; the
    /// last two groups may be written as an IPv4 address.
    static func ipv6(_ bytes: ArraySlice<UInt8>) throws(AddressTextRefusal) -> [UInt8] {
        var doubleColon: Int?
        var index = bytes.startIndex
        while index + 1 < bytes.endIndex {
            if bytes[index] == colon, bytes[index + 1] == colon {
                // A second `::`, or `:::`, which holds two.
                guard doubleColon == nil else { throw .notAnAddress }
                doubleColon = index
            }
            index += 1
        }
        guard let doubleColon else {
            let groups = try groups(bytes, endsAddress: true)
            guard groups.count == 8 else { throw .notAnAddress }
            return octets(groups)
        }
        let head = try groups(bytes[..<doubleColon], endsAddress: false)
        let tail = try groups(bytes[(doubleColon + 2)...], endsAddress: true)
        guard head.count + tail.count <= 7 else { throw .notAnAddress }
        return octets(head + [UInt16](repeating: 0, count: 8 - head.count - tail.count) + tail)
    }

    /// The groups between colons, none of them empty. When they end the address, the last may be an IPv4 address,
    /// which counts as two groups.
    static func groups(_ bytes: ArraySlice<UInt8>, endsAddress: Bool) throws(AddressTextRefusal) -> [UInt16] {
        guard !bytes.isEmpty else { return [] }
        var groups: [UInt16] = []
        var start = bytes.startIndex
        while true {
            // Nine groups are too many whatever follows, so the loop runs at most nine times.
            guard groups.count <= 8 else { throw .notAnAddress }
            let end = bytes[start...].firstIndex(of: colon) ?? bytes.endIndex
            let group = bytes[start ..< end]
            if group.contains(dot) {
                guard endsAddress, end == bytes.endIndex else { throw .notAnAddress }
                let tail = try ipv4(group)
                groups.append(UInt16(tail[0]) << 8 | UInt16(tail[1]))
                groups.append(UInt16(tail[2]) << 8 | UInt16(tail[3]))
                break
            }
            try groups.append(hexGroup(group))
            guard end < bytes.endIndex else { break }
            start = end + 1
        }
        return groups
    }

    /// One group of an IPv6 address: one to four hex digits, in either case.
    static func hexGroup(_ group: ArraySlice<UInt8>) throws(AddressTextRefusal) -> UInt16 {
        guard !group.isEmpty else { throw .notAnAddress }
        var value: UInt16 = 0
        for byte in group {
            guard let digit = hexValue(byte) else { throw .notAnAddress }
            value = value &<< 4 | UInt16(digit)
        }
        guard group.count <= 4 else { throw .partOutOfRange }
        return value
    }

    /// The prefix length: decimal, no zero before its other digits, at most the family's width.
    static func length(_ bytes: ArraySlice<UInt8>, width: UInt8) throws(AddressTextRefusal) -> UInt8 {
        guard !bytes.isEmpty, bytes.allSatisfy(isDigit) else { throw .notAnAddress }
        guard bytes.count == 1 || bytes.first != zero else { throw .leadingZero }
        guard bytes.count <= 3 else { throw .lengthOutOfRange }
        let value = bytes.reduce(0) { $0 * 10 + Int($1 - zero) }
        guard value <= Int(width) else { throw .lengthOutOfRange }
        return UInt8(value)
    }

    static func octets(_ groups: [UInt16]) -> [UInt8] {
        groups.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
    }

    static func isDigit(_ byte: UInt8) -> Bool {
        (zero ... UInt8(ascii: "9")).contains(byte)
    }

    static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case zero ... UInt8(ascii: "9"): byte - zero
        case UInt8(ascii: "a") ... UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A") ... UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}
