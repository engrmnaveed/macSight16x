// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One string of the table's pool: its kind and its bytes. A name is held with its labels in reverse order
/// (`example.code.api` for `api.code.example`). The pool holds each string once, sorted by kind and then by bytes, and
/// records refer to a string by its place in the pool.
///
/// The compiler collects strings as these values, its keys while it numbers them; a table holds them in a
/// `TablePool`. Encoded as its kind, its length (1 to 255) and its bytes.
struct TableString: Hashable {
    enum Kind: UInt8, CaseIterable {
        /// A host name, labels reversed, in the observed form's bytes (lower case, no final dot). A name an entry, a
        /// grant or a class refers to must also be in the written form.
        case name = 1
        /// An agent's registry key.
        case agentKey = 2
        /// A team identifier.
        case team = 3
        /// A signing identifier.
        case signingIdentifier = 4
        /// A category of the knowledge base.
        case categoryKey = 5
        /// A service of the knowledge base.
        case serviceKey = 6
    }

    let kind: Kind
    let bytes: [UInt8]

    /// A host name, held with its labels reversed.
    init(name: HostName) {
        kind = .name
        bytes = Self.reversedLabels(name.untrustedBytes)
    }

    init(kind: Kind, text: String) {
        self.kind = kind
        bytes = Array(text.utf8)
    }

    init(kind: Kind, bytes: [UInt8]) {
        self.kind = kind
        self.bytes = bytes
    }

    /// Whether this string comes before another in the pool: by kind, then byte by byte, a shorter string first where
    /// one starts the other.
    func precedes(_ other: TableString) -> Bool {
        Self.precedes(kind, bytes, other.kind, other.bytes)
    }

    /// Whether a string of `kind` and `bytes` comes before one of `otherKind` and `otherBytes` in the pool.
    static func precedes(
        _ kind: Kind,
        _ bytes: some Sequence<UInt8>,
        _ otherKind: Kind,
        _ otherBytes: some Sequence<UInt8>
    ) -> Bool {
        kind.rawValue != otherKind.rawValue
            ? kind.rawValue < otherKind.rawValue
            : bytes.lexicographicallyPrecedes(otherBytes)
    }

    /// The labels of a dotted name in reverse order. It is its own inverse.
    static func reversedLabels(_ bytes: some BidirectionalCollection<UInt8>) -> [UInt8] {
        // One pass from the end, copying each label once into an array of the same size; empty labels are kept.
        let dot = UInt8(ascii: ".")
        var reversed: [UInt8] = []
        reversed.reserveCapacity(bytes.count)
        var end = bytes.endIndex
        var index = bytes.endIndex
        while index > bytes.startIndex {
            bytes.formIndex(before: &index)
            if bytes[index] == dot {
                reversed.append(contentsOf: bytes[bytes.index(after: index) ..< end])
                reversed.append(dot)
                end = index
            }
        }
        reversed.append(contentsOf: bytes[bytes.startIndex ..< end])
        return reversed
    }

    /// What a string of the pool may be used as once its bytes are checked.
    struct Use: OptionSet {
        let rawValue: UInt8

        /// A name in the observed form: what `knownNames` may refer to.
        static let observedName = Use(rawValue: 1)
        /// A name in the written form as well: what an entry, a grant or a class may refer to.
        static let writtenName = Use(rawValue: 2)
        /// A key, a team or a signing identifier of its kind.
        static let key = Use(rawValue: 4)
    }

    /// What a string of `kind` and `bytes` may be used as, or `nil` if its bytes break the rule for its kind. A name
    /// must be in the observed form exactly as held, with no capital to fold and no final dot.
    static func use(of kind: Kind, _ bytes: some BidirectionalCollection<UInt8>) -> Use? {
        // Every kind is ASCII; anything else is no string of the pool.
        guard bytes.allSatisfy({ $0 < 0x80 }), let text = String(bytes: bytes, encoding: .ascii) else { return nil }
        switch kind {
        case .name:
            let forward = Self.reversedLabels(bytes)
            guard let observed = HostName(observedBytes: forward.span), observed.untrustedBytes == forward,
                  let forwardText = String(bytes: forward, encoding: .ascii)
            else { return nil }
            return (try? HostName(written: forwardText)) == nil ? .observedName : [.observedName, .writtenName]
        case .agentKey, .categoryKey, .serviceKey:
            return PolicyText.isKey(text) ? .key : nil
        case .team, .signingIdentifier:
            // The rule `AppSignature` holds each part to, with a stand-in for the other part.
            let team = kind == .team ? text : "ABCDEFGHIJ"
            let identifier = kind == .signingIdentifier ? text : "a"
            return (try? AppSignature(team: team, signingIdentifier: identifier)) == nil ? nil : .key
        }
    }
}
