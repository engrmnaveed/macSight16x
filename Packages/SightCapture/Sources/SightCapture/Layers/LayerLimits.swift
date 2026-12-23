// SPDX-License-Identifier: Apache-2.0

/// The most the packet decoders will follow in one packet, whatever its bytes say.
///
/// A packet may be hostile, so every chain in it has an end here. Bytes past a limit are kept and shown as not decoded;
/// reaching one is never an error. The rest of the work is bounded by the packet's length: no byte is read as two
/// fields, and one is looked at ahead of its reading a fixed number of times.
public enum LayerLimits {
    /// The most layers inside one another. Real packets have three to six; packets inside packets (RFC 2003, RFC 2473)
    /// and packets that an ICMP error quotes add two or three each time.
    public static let depth = 16

    /// The most extension headers of one IPv6 packet. RFC 8200 §4.1 names seven places for them and says each kind
    /// should appear once, Destination Options twice, but that a reader must take them in any number.
    public static let extensionHeaders = 16

    /// The most VLAN tags of one Ethernet frame: a provider's and a customer's, the two types of tag there are (IANA's
    /// registry "IEEE 802 Numbers").
    public static let vlanTags = 2

    /// The most options read from one packet, those of all its layers together. A TCP or IPv4 header has room for 40,
    /// but an IPv6 options header for 2,046, and a packet may have many. A host may refuse a header with more than
    /// eight (RFC 8504 §5.3).
    public static let options = 256

    /// The most addresses and numbers read from the options of one DHCP message. One option has room for 63 addresses
    /// or 255 codes of other options, and a message may have hundreds.
    public static let optionValues = 256

    /// The most lines read of an HTTP message's headers. A segment has room for hundreds. RFC 9110 §5.4 sets no limit
    /// but lets a reader have one, and this is chosen to be past what a message has.
    public static let headerLines = 128
}
