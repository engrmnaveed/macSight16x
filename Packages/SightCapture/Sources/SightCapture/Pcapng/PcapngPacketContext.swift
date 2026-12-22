// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a packet's interface says about how to read the packet: its link type, snapshot length and clock.
///
/// The reader keeps one for each interface of the section it is reading, and nothing else of the interface. Its
/// fields are stored widest first, so that it takes 16 bytes.
public struct PcapngPacketContext: Sendable, Hashable, Codable {
    /// Seconds to add to the timestamp.
    public let timestampOffset: Int64
    /// The most bytes of a packet that were kept, or 0 for no limit.
    public let snapLength: UInt32
    /// What the packet's bytes start with.
    public let linkType: PcapngLinkType
    /// The unit of the packet's timestamp.
    public let timestampResolution: PcapngTimestampResolution

    /// The context of the packets of `interface`, with the specification's defaults for what it does not state.
    public init(interface: PcapngInterface) {
        linkType = interface.linkType
        snapLength = interface.snapLength
        timestampResolution = interface.timestampResolution ?? .microseconds
        timestampOffset = interface.timestampOffset ?? 0
    }

    /// When the packet was seen, as a duration since 1970-01-01 00:00:00 UTC, or not reported when the file holds no
    /// time for it. It never traps.
    public func time(of packet: PcapngPacket) -> Observed<Duration> {
        guard let timestamp = packet.timestamp else { return .unknown(.notReported) }
        // At most about 2^124 attoseconds plus 2^63 seconds: well inside Duration's 128 bits.
        return .known(.seconds(timestampOffset) + timestampResolution.duration(of: timestamp))
    }

    /// How many bytes a simple packet block holds of a packet that had `original` bytes on the wire: as many as the
    /// interface keeps (the draft, section 4.4).
    func keptLength(of original: UInt32) -> Int {
        Int(snapLength == 0 ? original : min(original, snapLength))
    }

    /// The timestamp to write for a packet seen at `time` since 1970 UTC, rounded down to the resolution, or nil if
    /// it is before the interface's offset or too far after it to count in 64 bits.
    public func timestamp(for time: Duration) -> UInt64? {
        let offset = Int128(timestampOffset) * 1_000_000_000_000_000_000
        let since = time.attoseconds.subtractingReportingOverflow(offset)
        guard !since.overflow else { return nil }
        return timestampResolution.units(of: Duration(attoseconds: since.partialValue))
    }
}
