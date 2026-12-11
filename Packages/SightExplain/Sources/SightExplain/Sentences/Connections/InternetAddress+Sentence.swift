// SPDX-License-Identifier: Apache-2.0

import SightNet

extension InternetAddress {
    /// The address as a sentence writes it: IPv4 in dotted decimal ("203.0.113.42"), and IPv6 in the form RFC 5952
    /// recommends ("2001:db8::1"): lowercase, no leading zeros in a group, and the longest run of two or more zero
    /// groups (the first, when two are as long) written as "::". An IPv4-mapped IPv6 address is written as the IPv4
    /// address it carries, as the policy and the grouper read it.
    ///
    /// It is made from the address's bytes alone, so it holds nothing a program could choose but the numbers, and it is
    /// ASCII, so it needs no isolate pair in a sentence.
    var sentenceText: String {
        let address = ipv4MappedAsIPv4
        let bytes = address.octets
        guard address.family == .ipv6 else {
            return bytes.map(String.init).joined(separator: ".")
        }
        let groups = stride(from: 0, to: bytes.count, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
        let run = Self.longestZeroRun(groups)
        let hex = groups.map { String($0, radix: 16) }
        guard let run else { return hex.joined(separator: ":") }
        let before = hex[..<run.lowerBound].joined(separator: ":")
        let after = hex[run.upperBound...].joined(separator: ":")
        return before + "::" + after
    }

    /// The first of the longest runs of two or more zero groups, or `nil` when there is none (RFC 5952 §4.2).
    private static func longestZeroRun(_ groups: [UInt16]) -> Range<Int>? {
        var best: Range<Int>?
        var start: Int?
        for index in 0 ... groups.count {
            if index < groups.count, groups[index] == 0 {
                start = start ?? index
                continue
            }
            if let first = start, index - first >= 2, index - first > (best?.count ?? 0) {
                best = first ..< index
            }
            start = nil
        }
        return best
    }
}
