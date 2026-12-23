// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// A window on untrusted bytes. Every read says how many bytes it needs and gives nil when they are not there, so
/// nothing here can trap or read outside the window.
struct ByteWindow {
    private let bytes: ArraySlice<UInt8>

    init(_ bytes: ArraySlice<UInt8>) {
        self.bytes = bytes
    }

    init(_ bytes: [UInt8]) {
        self.bytes = bytes[...]
    }

    var count: Int {
        bytes.count
    }

    /// The window from `offset` on, for at most `length` bytes; nil when `offset` is past the end.
    func from(_ offset: Int, length: Int = .max) -> ByteWindow? {
        guard offset >= 0, offset <= bytes.count, length >= 0 else {
            return nil
        }
        return ByteWindow(bytes.dropFirst(offset).prefix(length))
    }

    /// The bytes from `offset` on, at most `length` of them; none when `offset` is past the end.
    func bytes(from offset: Int, length: Int) -> ArraySlice<UInt8> {
        from(offset, length: length)?.bytes ?? []
    }

    func byte(_ offset: Int) -> UInt8? {
        guard offset >= 0, offset < bytes.count else {
            return nil
        }
        return bytes[bytes.startIndex + offset]
    }

    /// A number `width` bytes wide (1 to 8), its first byte the most significant.
    func big(_ offset: Int, _ width: Int) -> UInt64? {
        guard let field = field(offset, width) else {
            return nil
        }
        return field.reduce(0) { $0 << 8 | UInt64($1) }
    }

    /// A number `width` bytes wide (1 to 8), its first byte the least significant.
    func little(_ offset: Int, _ width: Int) -> UInt64? {
        guard let field = field(offset, width) else {
            return nil
        }
        return field.reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }

    func number(_ offset: Int, _ width: Int, _ order: PcapngByteOrder) -> UInt64? {
        order == .bigEndian ? big(offset, width) : little(offset, width)
    }

    private func field(_ offset: Int, _ width: Int) -> ArraySlice<UInt8>? {
        guard offset >= 0, (1 ... 8).contains(width), bytes.count >= width, offset <= bytes.count - width else {
            return nil
        }
        return bytes.dropFirst(offset).prefix(width)
    }

    /// Whether the field at `offset`, of at most `limit` bytes and ended by a zero or by its limit, is exactly `text`.
    func holds(_ text: String, at offset: Int, limit: Int) -> Bool {
        guard let field = from(offset, length: limit) else {
            return false
        }
        return field.bytes.prefix { $0 != 0 }.elementsEqual(text.utf8)
    }
}

/// An IP address, as two numbers so that a table of them holds no arrays. IPv4 is kept as itself, not as IPv6.
struct Address: Hashable {
    var high: UInt64 = 0
    var low: UInt64
    var isIPv6: Bool

    init?(_ window: ByteWindow, at offset: Int, isIPv6: Bool) {
        self.isIPv6 = isIPv6
        if isIPv6 {
            guard let high = window.big(offset, 8), let low = window.big(offset + 8, 8) else {
                return nil
            }
            self.high = high
            self.low = low
        } else {
            guard let low = window.big(offset, 4) else {
                return nil
            }
            self.low = low
        }
    }

    /// The address of a truth file: 4 bytes or 16.
    init?(_ bytes: [UInt8]) {
        guard bytes.count == 4 || bytes.count == 16 else {
            return nil
        }
        self.init(ByteWindow(bytes), at: 0, isIPv6: bytes.count == 16)
    }
}

/// What a packet turned out to be, as far as its headers were read.
enum PacketShape: String, ReportEnum {
    case tcp, udp, icmp
    /// An IP packet of another transport, or whose extension headers were not followed to one.
    case otherTransport
    /// A later fragment of an IP packet, which holds no transport header.
    case fragment
    case arp
    /// A frame of another protocol.
    case notIP
    /// It ends inside a header, or a header's lengths disagree.
    case malformed
    /// Its link-layer header is of a kind not read here.
    case unknownLink
}

/// The headers of a packet, up to and including the transport header, and never past it.
struct PacketHeaders {
    struct Ends {
        var transport: Transport
        var source: Address
        var sourcePort: UInt16
        var destination: Address
        var destinationPort: UInt16
        /// TCP only: the sequence number, how much of its space the packet takes, and whether it opens a connection.
        var sequence: UInt32 = 0
        var sequenceLength: UInt32 = 0
        var isOpening = false
    }

    var shape: PacketShape
    var ends: Ends?

    private init(_ shape: PacketShape, _ ends: Ends? = nil) {
        self.shape = shape
        self.ends = ends
    }

    /// Reads the headers of `packet`, which starts with the link-layer header `link` names. `wireLength` is how long
    /// the packet was before the capture cut it.
    init(_ packet: ByteWindow, link: PcapngLinkType, wireLength: Int) {
        self = Self.read(packet, link: link, wireLength: wireLength)
    }

    private static func read(_ packet: ByteWindow, link: PcapngLinkType, wireLength: Int) -> PacketHeaders {
        switch link {
        case .ethernet:
            // A VLAN tag, when there is one, is four bytes in front of the type of what follows.
            let isTagged = packet.big(12, 2) == 0x8100
            switch packet.big(isTagged ? 16 : 12, 2) {
            case nil: return PacketHeaders(.malformed)
            case 0x0800, 0x86DD: return network(packet, at: isTagged ? 18 : 14, wireLength: wireLength)
            case 0x0806: return PacketHeaders(.arp)
            default: return PacketHeaders(.notIP)
            }
        case .null, .loop:
            // Four bytes of address family, in the capturing machine's byte order or in network order.
            return network(packet, at: 4, wireLength: wireLength)
        case .raw, .ipv4, .ipv6, PcapngLinkType(rawValue: 12):
            // 12 is the number `pcap/dlt.h` gives raw IP on this system; a file uses 101.
            return network(packet, at: 0, wireLength: wireLength)
        default:
            return PacketHeaders(.unknownLink)
        }
    }

    private static func network(_ packet: ByteWindow, at headerLength: Int, wireLength: Int) -> PacketHeaders {
        guard let network = packet.from(headerLength), let first = network.byte(0) else {
            return PacketHeaders(.malformed)
        }
        let length = max(0, wireLength - headerLength)
        switch first >> 4 {
        case 4: return ipv4(network, wireLength: length)
        case 6: return ipv6(network, wireLength: length)
        default: return PacketHeaders(headerLength == 4 ? .notIP : .malformed)
        }
    }

    private static func ipv4(_ packet: ByteWindow, wireLength: Int) -> PacketHeaders {
        guard let first = packet.byte(0), let stated = packet.big(2, 2), let fragment = packet.big(6, 2),
              let next = packet.byte(9), let source = Address(packet, at: 12, isIPv6: false),
              let destination = Address(packet, at: 16, isIPv6: false)
        else {
            return PacketHeaders(.malformed)
        }
        let headerLength = Int(first & 0x0F) * 4
        // A packet the network card is to cut up may state no length, being longer than the field can say.
        let total = stated == 0 ? wireLength : Int(stated)
        guard headerLength >= 20, total >= headerLength else {
            return PacketHeaders(.malformed)
        }
        guard fragment & 0x1FFF == 0 else {
            return PacketHeaders(.fragment)
        }
        return transport(packet.from(headerLength), next: next, length: total - headerLength, source, destination)
    }

    private static func ipv6(_ packet: ByteWindow, wireLength: Int) -> PacketHeaders {
        guard let stated = packet.big(4, 2), var next = packet.byte(6),
              let source = Address(packet, at: 8, isIPv6: true),
              let destination = Address(packet, at: 24, isIPv6: true)
        else {
            return PacketHeaders(.malformed)
        }
        let end = stated == 0 ? wireLength : 40 + Int(stated)
        var offset = 40
        // Hop-by-hop, routing, fragment and destination headers, a few at most: each gives the next one's kind.
        for _ in 0 ..< 4 {
            guard next == 0 || next == 43 || next == 44 || next == 60 else {
                break
            }
            guard let following = packet.byte(offset), let units = packet.byte(offset + 1) else {
                return PacketHeaders(.malformed)
            }
            if next == 44 {
                guard let fragment = packet.big(offset + 2, 2) else {
                    return PacketHeaders(.malformed)
                }
                guard fragment & 0xFFF8 == 0 else {
                    return PacketHeaders(.fragment)
                }
                offset += 8
            } else {
                offset += (Int(units) + 1) * 8
            }
            next = following
        }
        guard end >= offset else {
            return PacketHeaders(.malformed)
        }
        return transport(packet.from(offset), next: next, length: end - offset, source, destination)
    }

    /// `segment` is what follows the IP headers, nil when the packet was cut before their end, and `length` how long
    /// it was before the cut.
    private static func transport(
        _ segment: ByteWindow?, next: UInt8, length: Int, _ source: Address, _ destination: Address
    ) -> PacketHeaders {
        guard next == 6 || next == 17 else {
            return PacketHeaders(next == 1 || next == 58 ? .icmp : .otherTransport)
        }
        guard let segment, let sourcePort = segment.big(0, 2), let destinationPort = segment.big(2, 2) else {
            return PacketHeaders(.malformed)
        }
        var ends = Ends(
            transport: next == 6 ? .tcp : .udp,
            source: source, sourcePort: UInt16(truncatingIfNeeded: sourcePort),
            destination: destination, destinationPort: UInt16(truncatingIfNeeded: destinationPort)
        )
        guard next == 6 else {
            return PacketHeaders(length >= 8 ? .udp : .malformed, length >= 8 ? ends : nil)
        }
        guard let sequence = segment.big(4, 4), let words = segment.byte(12), let flags = segment.byte(13) else {
            return PacketHeaders(.malformed)
        }
        let headerLength = Int(words >> 4) * 4
        guard headerLength >= 20, length >= headerLength else {
            return PacketHeaders(.malformed)
        }
        // The opening and closing flags each take one number of the sequence.
        let flagged = (flags & 0x02 == 0 ? 0 : 1) + (flags & 0x01 == 0 ? 0 : 1)
        ends.sequence = UInt32(truncatingIfNeeded: sequence)
        ends.sequenceLength = UInt32(clamping: length - headerLength + flagged)
        ends.isOpening = flags & 0x02 != 0
        return PacketHeaders(.tcp, ends)
    }
}
