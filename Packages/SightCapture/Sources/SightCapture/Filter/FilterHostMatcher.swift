// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A `host:` value made ready to be put to names.
enum FilterHostMatcher: Sendable {
    /// That name, by the host rule.
    case name(HostName)
    /// That name and every name under it.
    case domain(HostName)
    /// Text no host name can be, compared exactly.
    case text(FilterTextMatcher)

    init(_ host: FilterHost) {
        switch host {
        case let .name(name):
            self = .name(name)
        case let .domain(name):
            self = .domain(name)
        case let .quoted(scalars):
            if let name = HostName(ObservedString(String(String.UnicodeScalarView(scalars)))) {
                self = .name(name)
            } else {
                self = .text(FilterTextMatcher(.exact(scalars)))
            }
        }
    }

    /// Whether an observed name is the host. One that is no host name is none of them; one that was cut is not known.
    func matches(_ observed: ObservedString) -> FilterAnswer {
        guard !observed.isTruncated else { return .notKnown }
        switch self {
        case let .name(name): return FilterAnswer(HostName(observed) == name)
        case let .domain(name): return FilterAnswer(HostName(observed)?.isWithin(name) == true)
        case let .text(text): return text.matches(observed)
        }
    }
}

/// An `address:` value made ready to be put to addresses: both sides are read with an IPv4-mapped IPv6 address as the
/// IPv4 address it carries.
struct FilterAddressMatcher: Sendable {
    private let address: InternetAddress
    private let length: UInt8

    init(_ prefix: AddressPrefix) {
        address = prefix.address.ipv4MappedAsIPv4
        // A mapped address has its first 96 bits set as mapped, the last of them a one, so its length is 96 at least.
        let isMapped = address.family != prefix.address.family
        length = isMapped ? max(prefix.length, 96) - 96 : prefix.length
    }

    func matches(_ observed: InternetAddress) -> Bool {
        observed.ipv4MappedAsIPv4.hasPrefix(address, length: length)
    }
}
