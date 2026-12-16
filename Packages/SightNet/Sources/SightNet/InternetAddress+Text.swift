// SPDX-License-Identifier: Apache-2.0

extension InternetAddress {
    /// The address written in one form: IPv4 in decimal; IPv6 as RFC 5952 §4 and §5 write it. `AddressPrefix.text`
    /// is the public way to it.
    var writtenText: String {
        let bytes = octets
        switch family {
        case .ipv4:
            return Self.decimal(bytes[...])
        case .ipv6:
            if bytes.prefix(10).allSatisfy({ $0 == 0 }), bytes[10] == 0xFF, bytes[11] == 0xFF {
                return "::ffff:" + Self.decimal(bytes[12...])
            }
            let groups = stride(from: 0, to: 16, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
            return Self.compressed(groups)
        }
    }

    /// Four bytes as decimal parts with dots between.
    private static func decimal(_ bytes: ArraySlice<UInt8>) -> String {
        bytes.map { String($0) }.joined(separator: ".")
    }

    /// Eight groups in lower-case hex, the longest run of two or more zero groups (the first of equal runs) as `::`.
    private static func compressed(_ groups: [UInt16]) -> String {
        var best: Range<Int>?
        var start = 0
        while start < groups.count {
            guard groups[start] == 0 else {
                start += 1
                continue
            }
            var end = start
            while end < groups.count, groups[end] == 0 {
                end += 1
            }
            if end - start >= 2, end - start > (best?.count ?? 0) {
                best = start ..< end
            }
            start = end
        }
        let hex = groups.map { String($0, radix: 16) }
        guard let best else { return hex.joined(separator: ":") }
        return hex[..<best.lowerBound].joined(separator: ":") + "::" + hex[best.upperBound...].joined(separator: ":")
    }
}
