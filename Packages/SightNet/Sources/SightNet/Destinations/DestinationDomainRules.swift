// SPDX-License-Identifier: Apache-2.0

/// The rules a knowledge base's domain must meet beyond the written form of the host-name rule (destinations.md §6.1).
/// Each reads the bytes of a name already in the written form: lower-case ASCII letters, digits, inner hyphens and
/// dots. None builds a pattern.
enum DestinationDomainRules {
    /// The last labels of the names reserved for special use that never reach a service on the internet: a name that
    /// ends in one of them is refused. `alt` is the one set aside for names outside the DNS (RFC 9476).
    static let specialUse: [[UInt8]] = ["localhost", "local", "internal", "invalid", "onion", "arpa", "alt"]
        .map { Array($0.utf8) }

    /// Whether a label has `-` as its third and fourth bytes: the form reserved for internationalized names in
    /// Punycode (`xn--`) and for other such encodings. Schema 1 holds no internationalized name, so a look-alike can
    /// never be listed as a service's domain.
    static func hasReservedLabel(_ bytes: [UInt8]) -> Bool {
        var start = 0
        while start < bytes.count {
            var end = start
            while end < bytes.count, bytes[end] != NameBytes.dot {
                end += 1
            }
            if end - start >= 4, bytes[start + 2] == NameBytes.hyphen, bytes[start + 3] == NameBytes.hyphen {
                return true
            }
            start = end + 1
        }
        return false
    }

    /// Whether the name's last label is one reserved for special use, so that the name is, or is under, a special-use
    /// name.
    static func isSpecialUse(_ bytes: [UInt8]) -> Bool {
        let start = (bytes.lastIndex(of: NameBytes.dot) ?? -1) + 1
        let last = bytes[start...]
        return specialUse.contains { last.elementsEqual($0) }
    }
}
