// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

extension Endpoint {
    /// The far end as one text: the address as `InternetAddress.sentenceText` writes it from its bytes, then ":" and the
    /// port through the formatter, an IPv6 address in square brackets before a port ("203.0.113.77:443",
    /// "[2001:db8::7]:443"). An IPv4-mapped IPv6 address is written as the IPv4 address it carries, and so is not
    /// bracketed. A port that cannot be right (0) is left out with its colon, never written as ":0".
    ///
    /// It is made from the address's bytes and the port's number alone, so it holds nothing a program could choose but
    /// the numbers; it is ASCII. Which family the address is comes from its bytes, never from reading its text.
    func sentenceText(formatter: SightFormatter) -> String {
        formatter.endpoint(
            address: address.sentenceText,
            isIPv6: address.ipv4MappedAsIPv4.family == .ipv6,
            port: Int(port)
        )
    }
}
