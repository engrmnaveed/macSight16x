// SPDX-License-Identifier: Apache-2.0

/// The members of one object of a data file, read by exact key: the first step of the reader of each kind of data
/// file once the strict reader (`DataFileReader`) has read the structure.
///
/// Keys are compared byte for byte, never as Unicode text, which would call canonically equivalent keys equal. The
/// strict reader has already refused an object that names a key twice.
public struct DataFileFields: Sendable {
    /// The object's members, in the order of the file.
    public let members: [DataFileMember]

    /// The object's members, or a refusal if the value is not an object.
    public init(_ node: DataFileNode) throws(DataFileFieldRefusal) {
        guard case let .object(members) = node else { throw .wrongType }
        self.members = members
    }

    /// Refuses a member whose key is not one of these.
    public func allow(_ keys: [String]) throws(DataFileFieldRefusal) {
        for member in members where !keys.contains(where: { $0.utf8.elementsEqual(member.key.utf8) }) {
            throw .unknownField
        }
    }

    /// The value under a key, compared byte for byte, or a refusal if there is none.
    public func value(_ key: String) throws(DataFileFieldRefusal) -> DataFileNode {
        guard let member = members.first(where: { $0.key.utf8.elementsEqual(key.utf8) }) else {
            throw .missingField
        }
        return member.value
    }

    /// The text under a key, or a refusal if there is none or it is not text.
    public func string(_ key: String) throws(DataFileFieldRefusal) -> String {
        guard case let .string(text) = try value(key) else { throw .wrongType }
        return text
    }

    /// The flag under a key, or a refusal if there is none or it is not `true` or `false`.
    public func bool(_ key: String) throws(DataFileFieldRefusal) -> Bool {
        guard case let .bool(flag) = try value(key) else { throw .wrongType }
        return flag
    }

    /// The array under a key, or a refusal if there is none or it is not an array.
    public func array(_ key: String) throws(DataFileFieldRefusal) -> [DataFileNode] {
        guard case let .array(elements) = try value(key) else { throw .wrongType }
        return elements
    }
}
