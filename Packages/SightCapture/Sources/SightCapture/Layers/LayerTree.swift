// SPDX-License-Identifier: Apache-2.0

/// A run of bytes and the layers read from them: a packet, for the Layers and Bytes panes of a recording.
///
/// The layers and their fields say where their bytes are in `bytes`, and never point outside them. Every byte belongs
/// to something: a layer's field, or a layer that says why its bytes were not decoded. So a field can be shown in the
/// bytes, and a byte found in the fields.
///
/// A tree is made only by decoding bytes, which is what makes its ranges true. It has no coded form for that reason:
/// to pass one on, pass the bytes on and decode them again.
public struct LayerTree: Sendable, Hashable {
    /// The bytes the layers were read from. Untrusted.
    public let bytes: PcapngBytes

    /// How many of the packet's bytes the capture did not keep, 0 when it kept them all.
    ///
    /// A layer's `missingBytes` counts its own. When bytes came after an IP packet with nothing around it, and none of
    /// them was kept, there is no layer to count them, and only this does.
    public let missingBytes: Int

    /// The outermost layers, in the order their bytes come. A packet has one, and a second for any bytes after it.
    public let layers: [Layer]

    /// The layers of the packet itself, outermost first: Ethernet, IPv4, TCP. Where a layer carries several, the first
    /// is taken. It stops before a packet that an ICMP error quotes, which is another packet.
    public var path: [Layer] {
        var path: [Layer] = []
        var next = layers.first
        while let layer = next, !layer.isQuoted {
            path.append(layer)
            next = layer.carried.first
        }
        return path
    }

    /// The first layer of this kind on `path`, if there is one.
    public func layer(_ kind: LayerKind) -> Layer? {
        path.first { $0.kind == kind }
    }

    /// The bytes of a range of this tree. Untrusted. Any part of the range past the end is left out.
    public func untrusted(_ range: Range<Int>) -> ArraySlice<UInt8> {
        bytes.untrusted[range.clamped(to: 0 ..< bytes.count)]
    }
}

public extension LayerTree {
    /// Decodes a captured packet whose interface has this link type (`PcapngPacketContext.linkType`).
    init(decoding packet: PcapngPacket, linkType: PcapngLinkType) {
        self.init(decoding: packet.data, originalLength: Int(packet.originalLength), linkType: linkType)
    }

    /// Decodes a packet's bytes. `originalLength` is its length on the wire, more than there are bytes when the
    /// capture kept only the packet's start; a length smaller than that is taken as the number of bytes.
    internal init(decoding bytes: PcapngBytes, originalLength: Int, linkType: PcapngLinkType) {
        let length = max(bytes.count, originalLength)
        let stretch = Stretch(start: 0, end: bytes.count, wireEnd: length)
        var decoder = LayerDecoder(bytes: bytes.untrusted)
        let layers = decoder.packet(NextLayer(linkType: linkType), in: stretch)
        self.init(bytes: bytes, missingBytes: length - bytes.count, layers: layers)
    }
}
