// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The most the DNS answer parser and the TLS ClientHello parser will read, keep or follow.
///
/// Every input to these parsers was written by a program Sight does not control, so what reading one may cost is
/// bounded here and not by the input. Reaching a limit ends the reading cleanly, with a flag or a fixed outcome.
public enum NameSourceLimits {
    // MARK: Names, both parsers

    /// The longest name on the DNS wire, in bytes, length bytes and the final zero byte included (RFC 1035 §2.3.4,
    /// §3.1; RFC 2181 §11). A longer name cannot be looked up, so it is never a host name.
    public static let nameWireBytes = 255

    /// The longest name as text, in bytes, without a final dot: the wire's 255 less its first length byte and its
    /// final zero byte. The host-name rule's limit (`HostName.maximumBytes`), which both parsers apply.
    public static let nameTextBytes = HostName.maximumBytes

    /// The longest label, in bytes (RFC 1035 §2.3.4; RFC 2181 §11). Its length byte has six bits for it. The
    /// host-name rule's limit (`HostName.maximumLabelBytes`).
    public static let labelBytes = HostName.maximumLabelBytes

    // MARK: DNS answers

    /// The largest DNS message, in bytes. TCP carries a message's length in two bytes (RFC 1035 §4.2.2), and a
    /// UDP datagram cannot be larger, so anything larger is not one message.
    public static let dnsMessageBytes = 65535

    /// The most answer records examined in one message. Real answers hold a handful; this bounds the work a message
    /// with tens of thousands of tiny records could ask for, and with `dnsAliasLinks` the most that comparing each
    /// record's names with the names of the chain can cost.
    public static let dnsRecordsExamined = 64

    /// The most CNAME links followed from the asked name. A few links are usual; a longer chain is flagged and not
    /// followed, so that the work a message can ask for stays low.
    public static let dnsAliasLinks = 8

    /// The most addresses kept from one message. More than this for one name is not an answer a program uses. Each
    /// address comes from its own record, so while `dnsRecordsExamined` is no larger than this, no message reaches it.
    public static let dnsAddresses = 64

    /// The most compression pointers followed while reading one name. A name has at most 127 labels in its 255
    /// bytes, and a compressor needs at most one pointer for each. Pointers must also move strictly backward
    /// (`DNSAnswerParser`), so they cannot loop; this caps the cost of a long backward chain.
    public static let dnsPointerJumps = 127

    // MARK: TLS ClientHello

    /// The largest record fragment, in bytes: 2^14 (RFC 8446 §5.1). A longer record is malformed.
    public static let tlsRecordFragmentBytes = 16384

    /// The most bytes of a connection examined for its ClientHello, record headers included: one full record, its
    /// five-byte header and a fragment of 2^14 bytes (RFC 8446 §5.1). A hello in one record always fits. One split
    /// over several records fits while its headers and fragments together are no larger; a hello cut into many tiny
    /// records to make the reading slow does not. Past this the answer is "too large".
    public static let tlsBytesExamined = 5 + 16384

    /// The most ALPN protocol names kept from one ClientHello. Clients offer two or three; the rest are counted.
    public static let tlsProtocolNamesKept = 8
}
