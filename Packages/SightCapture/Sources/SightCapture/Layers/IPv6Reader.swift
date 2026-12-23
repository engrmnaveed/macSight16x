// SPDX-License-Identifier: Apache-2.0

/// IPv6, from RFC 8200 §3, and its extension headers: Hop-by-Hop Options, Routing, Fragment and Destination Options
/// from RFC 8200 §4, the Authentication Header from RFC 4302 §2, and the jumbo payload option from RFC 2675 §2 and §3.
///
/// The extension headers are fields of the IPv6 layer. The chain is followed in whatever order it comes, up to
/// `LayerLimits.extensionHeaders`, except that a Hop-by-Hop Options header can only come first. An Encapsulating
/// Security Payload is left as bytes, and so is a header of any other kind. Of those, the ones RFC 6275 and RFC 7401
/// define carry nothing after them. The one RFC 5533 §5.2 defines may carry a packet's payload, but a receiver must
/// replace the packet's addresses before it reads that, and what it replaces them with is not in the packet.
extension LayerDecoder {
    /// What a next header value stands for, when it is an extension header (the IANA registry "IPv6 Extension Header
    /// Types").
    private enum Extension: UInt64 {
        case hopByHop = 0
        case routing = 43
        case fragment = 44
        case authentication = 51
        case destination = 60
    }

    /// Nothing follows, whatever the length says (RFC 8200 §4.7).
    private static let noNextHeader: UInt64 = 59
    /// The fixed header's length.
    private static let fixedHeader = 40
    /// The most a payload length of two bytes can say. A jumbo payload is longer.
    private static let greatestPayload = 65535
    /// The type of a jumbo payload option (RFC 2675 §2).
    private static let jumboPayload: UInt64 = 0xC2

    /// What a chain of extension headers has said so far.
    private struct Chain {
        var next: UInt64
        /// Whether the packet's length is in a jumbo payload option, because the header's is zero before a Hop-by-Hop
        /// Options header (RFC 2675 §3).
        var isJumbo: Bool
        /// The length a jumbo payload option gave.
        var jumboLength: Int?
        /// Whether options were left unread, so that a length one of them gives may be missing.
        var hasUnreadOptions = false
        var isLaterFragment = false
    }

    mutating func readIPv6(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        let first = try reader.word(4)
        let version = reader.number(first, 0 ..< 4, .ipv6(.version))
        reader.number(first, 4 ..< 10, .ipv6(.differentiatedServices))
        reader.number(first, 10 ..< 12, .ipv6(.congestion))
        reader.number(first, 12 ..< 32, .ipv6(.flowLabel))
        guard version == 6 else { throw .malformed(.version) }
        let payloadLength = try reader.size(2, .ipv6(.payloadLength))
        let next = try reader.number(1, .ipv6(.nextHeader))
        try reader.number(1, .ipv6(.hopLimit))
        try reader.address(.ipv6, .ipv6(.source))
        try reader.address(.ipv6, .ipv6(.destination))

        var chain = Chain(next: next, isJumbo: payloadLength == 0 && next == Extension.hopByHop.rawValue)
        if !chain.isJumbo {
            try reader.setLength(Self.fixedHeader + payloadLength)
        }
        var count = 0
        while !chain.isLaterFragment, let kind = Extension(rawValue: chain.next) {
            guard count < LayerLimits.extensionHeaders else { return .data(reader.rest, .limit) }
            guard kind != .hopByHop || count == 0 else { throw .malformed(.hopByHopNotFirst) }
            try readExtension(kind, &reader, &chain)
            count += 1
            if kind == .hopByHop {
                if chain.isJumbo, chain.jumboLength == nil, chain.hasUnreadOptions {
                    return .data(reader.rest, .limit)
                }
                try Self.setJumboLength(chain.jumboLength, isExpected: chain.isJumbo, &reader)
            }
        }
        if chain.isLaterFragment {
            return .data(reader.rest, .laterFragment)
        }
        guard chain.next != Self.noNextHeader else { return nil }
        return Self.carried(by: chain.next, inside: .ipv6, reader.rest)
    }

    /// Takes the length a jumbo payload option gives. The option and a payload length of zero come together or not at
    /// all, and it is only for a payload longer than the header can say (RFC 2675 §3).
    private static func setJumboLength(
        _ length: Int?,
        isExpected: Bool,
        _ reader: inout FieldReader
    ) throws(LayerStop) {
        guard isExpected || length != nil else { return }
        guard isExpected, let length, length > greatestPayload else { throw .malformed(.length) }
        try reader.setLength(fixedHeader + length)
    }

    private mutating func readExtension(
        _ kind: Extension,
        _ reader: inout FieldReader,
        _ chain: inout Chain
    ) throws(LayerStop) {
        let start = reader.offset
        switch kind {
        case .hopByHop:
            try reader.group(.ipv6(.hopByHopOptions)) { reader throws(LayerStop) in
                try readOptions(&reader, &chain, mayBeJumbo: true)
            }
        case .destination:
            try reader.group(.ipv6(.destinationOptions)) { reader throws(LayerStop) in
                try readOptions(&reader, &chain, mayBeJumbo: false)
            }
        case .routing:
            try reader.group(.ipv6(.routing)) { reader throws(LayerStop) in
                chain.next = try reader.number(1, .ipv6(.nextHeader))
                let length = try reader.size(1, .ipv6(.headerLength), unit: 8, base: 8)
                try reader.number(1, .ipv6(.routingType))
                try reader.number(1, .ipv6(.segmentsLeft))
                let end = try reader.headerEnd(length, from: start)
                try reader.bytes(end - reader.offset, .ipv6(.routingData))
            }
        case .fragment:
            try reader.group(.ipv6(.fragment)) { reader throws(LayerStop) in
                try readFragment(&reader, &chain)
            }
        case .authentication:
            try reader.group(.ipv6(.authentication)) { reader throws(LayerStop) in
                chain.next = try reader.number(1, .ipv6(.nextHeader))
                let length = try reader.size(1, .ipv6(.headerLength), unit: 4, base: 8)
                try reader.number(2, .ipv6(.reserved))
                try reader.number(4, .ipv6(.securityParameters))
                try reader.number(4, .ipv6(.sequence))
                let end = try reader.headerEnd(length, from: start)
                try reader.bytes(end - reader.offset, .ipv6(.checkValue))
            }
        }
    }

    /// A Fragment header. It always has eight bytes. A jumbo payload is never sent in fragments, and RFC 2675 §3 has a
    /// receiver report a packet with both as a format error.
    private func readFragment(_ reader: inout FieldReader, _ chain: inout Chain) throws(LayerStop) {
        chain.next = try reader.number(1, .ipv6(.nextHeader))
        try reader.number(1, .ipv6(.reserved))
        let word = try reader.word(2)
        let fragmentOffset = reader.size(word, 0 ..< 13, .ipv6(.fragmentOffset), unit: 8)
        reader.number(word, 13 ..< 15, .ipv6(.reserved))
        let hasMore = reader.flag(word, 15, .ipv6(.moreFragments))
        try reader.number(4, .ipv6(.identification))
        guard !chain.isJumbo else { throw .malformed(.jumboFragment) }
        chain.isLaterFragment = fragmentOffset > 0
        if hasMore {
            reader.openEnd()
        }
    }

    /// A Hop-by-Hop or Destination Options header: the next header and the length, then options of a type, the length
    /// of their data and the data. A type of zero is one byte of padding, with no length (RFC 8200 §4.2).
    ///
    /// Both headers take their types from one list, and an option may be for one of them only. The jumbo payload
    /// option is for Hop-by-Hop Options (RFC 2675 §2): in the other its type is a number like any, and it says nothing.
    private mutating func readOptions(
        _ reader: inout FieldReader,
        _ chain: inout Chain,
        mayBeJumbo: Bool
    ) throws(LayerStop) {
        let start = reader.offset
        chain.next = try reader.number(1, .ipv6(.nextHeader))
        let length = try reader.size(1, .ipv6(.headerLength), unit: 8, base: 8)
        let end = try reader.headerEnd(length, from: start)
        var jumboLength: Int?
        let isWhole = try reader.options(
            until: end,
            .ipv6(.option),
            notRead: .ipv6(.optionsNotRead),
            budget: &optionsLeft
        ) { reader throws(LayerStop) in
            let type = try reader.number(1, .ipv6(.optionType))
            guard type != 0 else { return true }
            let length = try reader.size(1, .ipv6(.optionLength))
            try reader.requireOption(length)
            if mayBeJumbo, type == Self.jumboPayload {
                guard length == 4 else { throw .malformed(.optionLength) }
                jumboLength = try reader.size(4, .ipv6(.jumboLength))
            } else {
                try reader.bytes(length, .ipv6(.optionData))
            }
            return true
        }
        chain.jumboLength = jumboLength
        chain.hasUnreadOptions = !isWhole
    }
}
