// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One layer of a packet: a protocol's header with its fields, and what it carries.
public struct Layer: Sendable, Hashable {
    /// Which protocol it is.
    public let kind: LayerKind

    /// Whether it starts another packet, which an ICMP error quotes to say what it is about. That packet's addresses
    /// and ports are not this one's.
    public let isQuoted: Bool

    /// Where the layer's bytes are, what it carries and any bytes after that included. Within the layer that carries
    /// this one.
    public let range: Range<Int>

    /// Whether the layer was decoded, and why not if not.
    public let condition: LayerCondition

    /// How many more bytes the layer has than are here: 0 for a layer that is whole. They are missing when the capture
    /// kept only the start of the packet, when an ICMP error quotes only the start of one, or when the rest is in later
    /// fragments. Not known when nothing here says where the layer ends, as for an HTTP message that may go on in later
    /// segments. Such a message knows it only when all of it is here and says where it ends.
    public let missingBytes: Observed<Int>

    /// The layer's own fields, in the order their bytes come. Bytes after what the layer carries are the last field
    /// (`LayerFieldName.trailer`), and so are the bytes that were left when decoding stopped
    /// (`LayerFieldName.undecoded`).
    public let fields: [LayerField]

    /// The layers this one carries, in the order their bytes come. Empty when it carries nothing or decoding stopped.
    /// One, except in a TCP segment with several HTTP messages.
    public let carried: [Layer]

    /// The first field of this name, among the fields and their parts.
    public func field(_ name: LayerFieldName) -> LayerField? {
        for field in fields {
            if let found = field.first(name) {
                return found
            }
        }
        return nil
    }
}

/// The protocols decoded into layers.
public enum LayerKind: String, Sendable, Hashable, CaseIterable {
    /// An Ethernet frame.
    case ethernet
    /// The Address Resolution Protocol.
    case arp
    /// Internet Protocol version 4.
    case ipv4
    /// Internet Protocol version 6, with its extension headers.
    case ipv6
    /// The Internet Control Message Protocol for IPv4.
    case icmp
    /// The Internet Control Message Protocol for IPv6, with Neighbor Discovery.
    case icmpv6
    /// The Transmission Control Protocol.
    case tcp
    /// The User Datagram Protocol.
    case udp
    /// The Dynamic Host Configuration Protocol for IPv4, with BOOTP, which it extends.
    case dhcp
    /// The Hypertext Transfer Protocol, version 1.1 or 1.0, in clear text: a message's first line and its headers.
    case http
    /// Bytes that no decoder reads. Its condition says why.
    case data
}

/// Whether a layer was decoded, and why not if not.
public enum LayerCondition: Sendable, Hashable {
    /// All of its fields were read.
    case decoded
    /// Its fields go on past the bytes that are here, so it is decoded as far as they go. The packet is not at fault:
    /// the capture kept only its start, an ICMP error quotes only its start, or the rest is in later fragments or, for
    /// an HTTP message, in later segments.
    case cutShort
    /// It breaks its protocol's format, and decoding stopped there.
    case malformed(LayerMalformation)
    /// Its bytes were not decoded.
    case notDecoded(LayerNotDecodedReason)
}

/// How a layer breaks its protocol's format. Each is fixed and carries nothing from the packet.
public enum LayerMalformation: String, Sendable, Hashable, CaseIterable {
    /// It ends inside its fields, though the whole of it is here.
    case endsInside
    /// Its version is not the one the layer around it said.
    case version
    /// Its header's length is less than its fixed fields, or runs past its end.
    case headerLength
    /// Its whole length, or that of what it carries, is less than its fixed fields or runs past its end.
    case length
    /// An option's length is less than an option can be, wrong for its kind, or runs past the options.
    case optionLength
    /// The two bytes that say what a frame carries are neither a length nor a type (1501 to 1535).
    case typeOrLength
    /// A Hop-by-Hop Options header is not the first after the IPv6 header (RFC 8200 §4.1).
    case hopByHopNotFirst
    /// An IPv6 packet has a jumbo payload option and a Fragment header, which never go together (RFC 2675 §3).
    case jumboFragment
    /// An HTTP request's target is empty or has white space in it, or a response's status is not three digits
    /// (RFC 9112 §3 and §4).
    case startLine
    /// A line among HTTP's headers does not start with a name and a colon, or has a character no header may have
    /// (RFC 9112 §5).
    case headerLine
}

/// Why bytes were not decoded. None of these is a fault in the packet.
public enum LayerNotDecodedReason: String, Sendable, Hashable, CaseIterable {
    /// They belong to a protocol no decoder here reads, or nothing says to which.
    case noDecoder
    /// The capture's link type is one no decoder here reads.
    case linkType
    /// They are a later fragment of a packet, which starts in another one.
    case laterFragment
    /// They are an Encapsulating Security Payload (RFC 4303): encrypted, unless its two ends agreed otherwise, which
    /// nothing in the packet says.
    case securityPayload
    /// They are the content of an HTTP message whose headers give its length. Content is never decoded.
    case messageBody
    /// They are what follows the headers of an HTTP message when nothing that is read says where its content ends:
    /// content, and perhaps more messages after it, which are not read.
    case messageRest
    /// They are nested deeper, or come after more HTTP messages, than Sight follows (`LayerLimits`).
    case limit
}
