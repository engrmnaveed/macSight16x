// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the bytes after a header are: a protocol to decode, or bytes that stay as they are, and why.
enum NextLayer {
    /// Bytes of this protocol. Never `.data`.
    case kind(LayerKind)
    /// IPv4 or IPv6, whichever the first four bits say.
    case internet
    /// Bytes that are not decoded.
    case data(LayerNotDecodedReason)

    /// What a packet starts with on an interface of this link type.
    init(linkType: PcapngLinkType) {
        switch linkType {
        case .ethernet: self = .kind(.ethernet)
        case .raw: self = .internet
        case .ipv4: self = .kind(.ipv4)
        case .ipv6: self = .kind(.ipv6)
        default: self = .data(.linkType)
        }
    }
}

/// What a layer carries: what to read it as, and its bytes.
struct CarriedBytes {
    var next: NextLayer
    var stretch: Stretch
    /// Whether the bytes are another packet that an ICMP error quotes.
    var isQuoted = false

    /// The bytes after a header, not decoded.
    static func data(_ rest: Stretch, _ reason: LayerNotDecodedReason = .noDecoder) -> CarriedBytes {
        CarriedBytes(next: .data(reason), stretch: rest)
    }
}

/// Decodes the layers of one packet from the outside in, as hostile input.
///
/// Each protocol's reader is an extension of this type in a file of its own. It reads the header's fields, checks the
/// lengths it states, and says what the bytes after it are. This type turns that into a layer, decodes what it
/// carries, and gives every byte left over to a field. A reader that stops leaves its layer with the fields it had and
/// carrying nothing. The layers are nested at most `LayerLimits.depth` deep, so the recursion is too.
struct LayerDecoder {
    private let bytes: [UInt8]
    private var depth = 0
    /// How many more options may be read in this packet.
    var optionsLeft = LayerLimits.options
    /// How many more HTTP messages, and lines of their headers, may be read in this packet.
    var messagesLeft = LayerLimits.messages
    var headerLinesLeft = LayerLimits.headerLines

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// The layers of a whole packet: the outermost, then a layer for any bytes past its end.
    mutating func packet(_ next: NextLayer, in stretch: Stretch) -> [Layer] {
        guard stretch.wireEnd != stretch.start else { return [] }
        let first = layer(CarriedBytes(next: next, stretch: stretch))
        guard first.range.upperBound < stretch.end else { return [first] }
        let after = Stretch(start: first.range.upperBound, end: stretch.end, wireEnd: stretch.wireEnd)
        return [first, layer(CarriedBytes(next: .data(.noDecoder), stretch: after))]
    }

    /// One layer, with what it carries. `outer` is the kind of the layer that carries it, if one does.
    private mutating func layer(_ carried: CarriedBytes, inside outer: LayerKind? = nil) -> Layer {
        let kind: LayerKind
        switch resolve(carried) {
        case let .kind(known): kind = known
        case let .data(reason): return Self.dataLayer(carried, reason)
        case .internet: return Self.dataLayer(carried, .noDecoder)
        }
        depth += 1
        defer { depth -= 1 }
        var reader = FieldReader(bytes: bytes, stretch: carried.stretch)
        var condition = LayerCondition.decoded
        var inner: [Layer] = []
        do throws(LayerStop) {
            if let next = try read(kind, inside: outer, &reader) {
                inner = layers(from: next, in: kind, &reader)
            }
        } catch {
            condition = error.condition
        }
        reader.finish(as: condition == .decoded ? .trailer : .undecoded)
        return Layer(
            kind: kind,
            isQuoted: carried.isQuoted,
            range: reader.layer.start ..< reader.layer.end,
            condition: condition,
            missingBytes: Self.missing(reader.layer),
            fields: reader.fields,
            carried: inner
        )
    }

    /// The layers that a layer of this kind carries, one after the other. There is one, unless it is an HTTP message
    /// that ends before its segment does. One that does not say where it ends takes the rest of the segment.
    private mutating func layers(
        from first: CarriedBytes,
        in kind: LayerKind,
        _ reader: inout FieldReader
    ) -> [Layer] {
        var layers: [Layer] = []
        var next: CarriedBytes? = first
        while let carried = next {
            let child = layer(carried, inside: kind)
            reader.pass(to: child.range.upperBound)
            // Bytes that are not decoded and not here have nothing to show. How many are missing, this layer says.
            if child.kind != .data || !child.range.isEmpty {
                layers.append(child)
            }
            next = child.kind == .http ? nextInSegment(reader) : nil
        }
        return layers
    }

    /// Reads one protocol's header and says what it carries, or `nil` when it carries nothing.
    private mutating func read(
        _ kind: LayerKind,
        inside outer: LayerKind?,
        _ reader: inout FieldReader
    ) throws(LayerStop) -> CarriedBytes? {
        switch kind {
        case .ethernet: try readEthernet(&reader)
        case .arp: try readARP(&reader)
        case .ipv4: try readIPv4(&reader)
        case .ipv6: try readIPv6(&reader)
        case .icmp: try readICMP(&reader)
        case .icmpv6: try readICMPv6(&reader)
        case .tcp: try readTCP(&reader)
        case .udp: try readUDP(&reader, inside: outer)
        case .dhcp, .http, .data: try readMessage(kind, &reader)
        }
    }

    /// Reads a message of a protocol that TCP or UDP carries.
    private mutating func readMessage(
        _ kind: LayerKind,
        _ reader: inout FieldReader
    ) throws(LayerStop) -> CarriedBytes? {
        switch kind {
        case .dhcp:
            try readDHCP(&reader)
            return nil
        case .http: return try readHTTP(&reader)
        default: return nil
        }
    }
}

extension LayerDecoder {
    /// Settles which IP version bytes hold, and turns away a protocol nested past the limit.
    private func resolve(_ carried: CarriedBytes) -> NextLayer {
        var next = carried.next
        if case .internet = next {
            let first = carried.stretch.start < carried.stretch.end ? bytes[carried.stretch.start] >> 4 : 0
            switch first {
            case 4: next = .kind(.ipv4)
            case 6: next = .kind(.ipv6)
            default: next = .data(.noDecoder)
            }
        }
        if case .kind = next, depth >= LayerLimits.depth {
            return .data(.limit)
        }
        return next
    }

    /// A layer of bytes that are not decoded.
    private static func dataLayer(_ carried: CarriedBytes, _ reason: LayerNotDecodedReason) -> Layer {
        Layer(
            kind: .data,
            isQuoted: carried.isQuoted,
            range: carried.stretch.start ..< carried.stretch.end,
            condition: .notDecoded(reason),
            missingBytes: missing(carried.stretch),
            fields: [],
            carried: []
        )
    }

    /// How many bytes of a stretch are not here.
    private static func missing(_ stretch: Stretch) -> Observed<Int> {
        stretch.wireEnd.map { .known($0 - stretch.end) } ?? .unknown(.notReported)
    }
}
