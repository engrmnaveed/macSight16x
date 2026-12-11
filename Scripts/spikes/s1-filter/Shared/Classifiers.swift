// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// Sorting a flow's observed values into the fixed cases of FlowFacts.swift. Every input here is untrusted: it is read,
// bounded, compared with fixed values and dropped. Nothing here keeps, copies out, logs or formats an input.

/// The class of a remote address.
enum AddressClassifier {
    /// The class of an IPv4 address given as its four bytes; `otherEndpoint` for any other length.
    static func ipv4(_ bytes: Data) -> AddressClass {
        guard bytes.count == 4 else {
            return .otherEndpoint
        }
        let base = bytes.startIndex
        return ipv4(bytes[base], bytes[base + 1], bytes[base + 2], bytes[base + 3])
    }

    static func ipv4(_ first: UInt8, _ second: UInt8, _ third: UInt8, _ fourth: UInt8) -> AddressClass {
        switch first {
        case 0:
            .unspecified
        case 127:
            .loopback
        case 10:
            .privateNetwork
        case 172 where (16 ... 31).contains(second), 192 where second == 168, 100 where (64 ... 127).contains(second):
            .privateNetwork
        case 169 where second == 254:
            .linkLocal
        case 224 ... 239:
            .multicastOrBroadcast
        case 255 where second == 255 && third == 255 && fourth == 255:
            .multicastOrBroadcast
        default:
            .publicNetwork
        }
    }

    /// The class of an IPv6 address given as its sixteen bytes; `otherEndpoint` for any other length.
    static func ipv6(_ bytes: Data) -> AddressClass {
        guard bytes.count == 16 else {
            return .otherEndpoint
        }
        let base = bytes.startIndex
        let first = bytes[base]
        let second = bytes[base + 1]
        let leadingZeroBytes = bytes.prefix(10).allSatisfy { $0 == 0 }
        if leadingZeroBytes, bytes[base + 10] == 0xFF, bytes[base + 11] == 0xFF {
            // An IPv4 address mapped into IPv6 (::ffff:0:0/96) is classed as the IPv4 address it carries.
            return ipv4(bytes[base + 12], bytes[base + 13], bytes[base + 14], bytes[base + 15])
        }
        if bytes.prefix(15).allSatisfy({ $0 == 0 }) {
            return bytes[base + 15] == 1 ? .loopback : (bytes[base + 15] == 0 ? .unspecified : .publicNetwork)
        }
        if first == 0xFE, second & 0xC0 == 0x80 {
            return .linkLocal
        }
        if first & 0xFE == 0xFC {
            return .privateNetwork
        }
        if first == 0xFF {
            return .multicastOrBroadcast
        }
        return .publicNetwork
    }
}

/// The class of a remote port.
enum PortClassifier {
    static func classify(_ port: UInt16) -> PortClass {
        switch port {
        case 0: .none
        case 53: .dns
        case 80: .http
        case 443: .https
        case 853: .dnsOverTLS
        case LabFixed.port: .lab
        default: .other
        }
    }
}

/// The class of a socket's family, transport and a flow's direction, from the system's numbers.
enum SocketClassifier {
    static func family(_ value: Int32) -> Family {
        switch value {
        case AF_INET: .ipv4
        case AF_INET6: .ipv6
        default: .other
        }
    }

    static func transport(_ value: Int32) -> Transport {
        switch value {
        case IPPROTO_TCP: .tcp
        case IPPROTO_UDP: .udp
        default: .other
        }
    }
}

/// What a flow's remote host name is, without keeping it.
enum HostnameReader {
    /// The longest name DNS allows, in bytes, without the final dot.
    static let longestName = 253

    /// The shape, length and lab match of a host name. The name is compared and measured, never copied out.
    static func facts(of name: String?) -> HostnameFacts {
        guard let name else {
            return .absent
        }
        let bytes = name.utf8
        let count = bytes.count
        if count == 0 {
            return HostnameFacts(shape: .empty, length: .zero, lab: .none)
        }
        let length = lengthClass(count)
        guard count <= longestName else {
            return HostnameFacts(shape: .name, length: length, lab: .none)
        }
        if isIPv4Literal(bytes) || isIPv6Literal(bytes) {
            return HostnameFacts(shape: .ipLiteral, length: length, lab: .none)
        }
        return HostnameFacts(shape: .name, length: length, lab: labName(bytes))
    }

    static func lengthClass(_ count: Int) -> NameLength {
        switch count {
        case ...0: .zero
        case ...15: .upTo15
        case ...31: .upTo31
        case ...63: .upTo63
        case ...127: .upTo127
        case ...longestName: .upTo253
        default: .over253
        }
    }

    /// Whether the bytes are a dotted-quad IPv4 address: four decimal numbers of at most 255, with no leading zeros.
    static func isIPv4Literal(_ bytes: String.UTF8View) -> Bool {
        var parts = 0
        var value = 0
        var digits = 0
        var leadingZero = false
        for byte in bytes {
            if byte == UInt8(ascii: ".") {
                guard digits > 0, parts < 3 else {
                    return false
                }
                parts += 1
                value = 0
                digits = 0
                leadingZero = false
                continue
            }
            guard byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9"), !leadingZero else {
                return false
            }
            if digits == 0, byte == UInt8(ascii: "0") {
                leadingZero = true
            }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
            digits += 1
            guard value <= 255, digits <= 3 else {
                return false
            }
        }
        return parts == 3 && digits > 0
    }

    /// Whether the bytes are an IPv6 address: hexadecimal digits, colons and the dots of an embedded IPv4 address,
    /// with at least two colons, optionally followed by a zone (`%` and a name). A host name can hold no colon, so
    /// this does not validate the address; it only tells a literal from a name.
    static func isIPv6Literal(_ bytes: String.UTF8View) -> Bool {
        var colons = 0
        for byte in bytes {
            if byte == UInt8(ascii: "%") {
                break
            }
            switch byte {
            case UInt8(ascii: ":"):
                colons += 1
            case UInt8(ascii: "0") ... UInt8(ascii: "9"), UInt8(ascii: "a") ... UInt8(ascii: "f"),
                 UInt8(ascii: "A") ... UInt8(ascii: "F"), UInt8(ascii: "."):
                continue
            default:
                return false
            }
        }
        return colons >= 2
    }

    /// Which lab name the bytes are, compared byte for byte with the three fixed names.
    static func labName(_ bytes: String.UTF8View) -> LabName {
        if bytes.elementsEqual(LabFixed.systemResolverName.utf8) {
            return .systemResolverName
        }
        if bytes.elementsEqual(LabFixed.socketName.utf8) {
            return .socketName
        }
        if bytes.elementsEqual(LabFixed.ownResolverName.utf8) {
            return .ownResolverName
        }
        return .none
    }
}
