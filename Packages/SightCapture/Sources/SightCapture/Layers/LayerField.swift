// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// One field of a layer: its name, its value, and where its bytes are.
public struct LayerField: Sendable, Hashable {
    /// Which field it is. Its label and its explanation are chosen by this, never by anything in the packet.
    public let name: LayerFieldName

    /// Where its bytes are, within its layer: every byte that holds any of it. Never empty.
    public let range: Range<Int>

    /// Which bits of `range` it is, counted from the most significant bit of the first byte, for a field that shares
    /// its bytes with others. `nil` when it has its bytes to itself.
    public let bits: Range<Int>?

    /// What it holds. Untrusted, as everything in a packet is.
    public let value: LayerFieldValue

    /// The fields inside it, in the order their bytes come: the bits of a set of flags, the parts of an option.
    public let parts: [LayerField]

    init(
        _ name: LayerFieldName,
        _ range: Range<Int>,
        bits: Range<Int>? = nil,
        value: LayerFieldValue,
        parts: [LayerField] = []
    ) {
        self.name = name
        self.range = range
        self.bits = bits
        self.value = value
        self.parts = parts
    }

    /// This field, or the first of its parts with this name.
    func first(_ name: LayerFieldName) -> LayerField? {
        if self.name == name {
            return self
        }
        for part in parts {
            if let found = part.first(name) {
                return found
            }
        }
        return nil
    }
}

/// What a field holds.
public enum LayerFieldValue: Sendable, Hashable {
    /// A number, as it is written: a port, a type, a sequence number.
    case number(UInt64)
    /// A length or an offset, in bytes, and the number written for it, which may count in larger units.
    case size(bytes: Int, written: UInt64)
    /// One bit.
    case flag(Bool)
    /// An IPv4 or IPv6 address.
    case address(InternetAddress)
    /// The hardware address of a network interface.
    case hardwareAddress(HardwareAddress)
    /// Text, with what is not UTF-8 replaced, and cut and marked when it is longer than an `ObservedString` holds. The
    /// field's range is all of it.
    case text(ObservedString)
    /// Bytes with no reading of their own. They are the tree's bytes at the field's range (`LayerTree.untrusted(_:)`).
    case bytes
    /// Bytes that are a secret or may hold one, such as a password. The range says that they are there and how many
    /// they are. They are not decoded, and are not for showing: neither from here nor from the tree's bytes.
    case hidden
    /// Nothing of its own: the field is its parts.
    case group

    /// The number written in the field, for a number, a size or a flag.
    public var written: UInt64? {
        switch self {
        case let .number(number), let .size(_, number): number
        case let .flag(isSet): isSet ? 1 : 0
        case .address, .hardwareAddress, .text, .bytes, .hidden, .group: nil
        }
    }
}

extension LayerFieldValue: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// What kind of value it is, and never the value. It is what a tree, a layer or a field prints of the packet, so
    /// one that is logged or dumped by accident shows no address and no port.
    public var description: String {
        switch self {
        case .number: "<number>"
        case .size: "<size>"
        case .flag: "<flag>"
        case .address: "<address>"
        case .hardwareAddress: "<hardware address>"
        case .text: "<text>"
        case .bytes: "<bytes>"
        case .hidden: "<hidden>"
        case .group: "<group>"
        }
    }

    /// What kind of value it is, and never the value.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a tree does not print its values.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
