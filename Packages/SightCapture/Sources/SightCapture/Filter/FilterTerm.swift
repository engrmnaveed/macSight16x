// SPDX-License-Identifier: Apache-2.0

import SightNet

/// One term of a filter: plain text, or a key and its value (filter-language.md §4).
public enum FilterTerm: Sendable, Hashable {
    /// Plain text: found anywhere in the names a record has. Exact or folded, never a pattern.
    case text(FilterText)
    /// `actor:`.
    case actor(FilterText)
    /// `process:`.
    case process(FilterText)
    /// `session:`.
    case session(FilterText)
    /// `rule:`.
    case rule(FilterText)
    /// `host:`.
    case host(FilterHost)
    /// `address:`: one address, or a prefix of them.
    case address(AddressPrefix)
    /// `port:`, compared.
    case port(FilterComparison<UInt16>)
    /// `pid:`, 1 to 2,147,483,647.
    case pid(Int32)
    /// `dir:`: `out` is outbound, `in` inbound.
    case direction(Direction)
    /// `protocol:`.
    case `protocol`(FilterProtocol)
    /// `tls:`.
    case tls(FilterTLS)
    /// `verdict:`.
    case verdict(FilterVerdict)
    /// `sent:`, in bytes.
    case sent(FilterComparison<UInt64>)
    /// `received:`, in bytes.
    case received(FilterComparison<UInt64>)
    /// `bytes:`, sent and received together, in bytes.
    case bytes(FilterComparison<UInt64>)
    /// `length:`, a packet's length on the wire, in bytes.
    case length(FilterComparison<UInt64>)
    /// `duration:`, in whole milliseconds.
    case duration(FilterComparison<UInt64>)
    /// `has:`: whether the record has something for the key to read.
    case has(FilterKey)
}
