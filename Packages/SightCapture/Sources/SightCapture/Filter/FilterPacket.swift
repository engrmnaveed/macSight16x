// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a filter reads of a decoded packet, made from its layers, the direction its recording states, and the
/// connection it was joined to.
///
/// It keeps these facts and none of the packet's bytes, and no key and no plain text searches those bytes. So what a
/// packet carries, a credential among it, cannot be found by asking for it.
public struct FilterPacket: FilterFacts {
    /// The names of who made it, by its connection.
    public let actor: Observed<FilterActorNames>

    /// The process's name, by its connection.
    public let processName: Observed<ObservedString>

    /// The process number, by its connection. The numbers a capture file gives a packet are not read: they are of
    /// processes that could have sent it, and macOS gives a number to another program later.
    public let pid: Observed<Int32>

    /// The agent session's project name, by its connection.
    public let session: Observed<ObservedString?>

    /// The name its connection's row shows, and never one from the packet's own bytes. Those can name a site that the
    /// row holds back: another account's, or a browser's.
    public let hostName: Observed<ObservedString>

    /// The far one of its ends (`PacketEnds`), or both when its direction is not known.
    public let farAddress: Observed<FilterFarEnd<InternetAddress>?>

    /// The far one of its ends, or both when its direction is not known.
    public let farPort: Observed<FilterFarEnd<UInt16>?>

    /// Which way the packet went, not its connection.
    public let direction: Observed<Direction>

    private let length: UInt64
    private let protocols: PacketProtocols

    /// What a filter reads of a packet.
    ///
    /// `direction` is what the packet's flags state (`PcapngPacketFlags.direction`), or `.notStated` when it has none.
    /// `connection` is what a filter reads of the connection it belongs to, as that one's row shows it, or `nil` when
    /// it belongs to none that Sight has a record of. Never `nil` because the row holds something back: such a
    /// connection has to be given for its packet to hold the same back.
    public init(_ tree: LayerTree, direction: PcapngPacketFlags.Direction, connection: FilterConnection?) {
        actor = connection?.actor ?? .unknown(.notReported)
        processName = connection?.processName ?? .unknown(.notReported)
        pid = connection?.pid ?? .unknown(.notReported)
        session = connection?.session ?? .unknown(.notReported)
        hostName = connection?.hostName ?? .unknown(.notReported)
        let ends = PacketEnds(of: tree, joinedTo: connection)
        self.direction = Self.direction(stated: direction, ends, connection)
        farAddress = Self.farEnd(ends.source.address, ends.destination.address, self.direction)
        farPort = Self.farEnd(ends.source.port, ends.destination.port, self.direction)
        // Bytes that are here were on the wire, whatever length the file states.
        length = UInt64(tree.bytes.count + tree.missingBytes)
        protocols = PacketProtocols(
            of: tree,
            showsAddress: connection?.farAddress.isKnown ?? true,
            showsPort: connection?.farPort.isKnown ?? true
        )
    }

    /// Whether the packet has a protocol, for `protocol:`. Not known when some of it was not read and may hold it.
    public func uses(_ value: FilterProtocol) -> Observed<Bool> {
        protocols.uses(value)
    }

    /// A packet, with its length on the wire.
    public var kind: FilterRecordKind {
        .packet(length: .known(length))
    }

    // MARK: Which end is the far one

    /// The end the direction points to, or either when it is not known.
    private static func farEnd<Value>(
        _ source: Observed<Value?>,
        _ destination: Observed<Value?>,
        _ direction: Observed<Direction>
    ) -> Observed<FilterFarEnd<Value>?> {
        switch direction {
        case .known(.inbound): return source.map { $0.map { .one($0) } }
        case .known(.outbound): return destination.map { $0.map { .one($0) } }
        case .unknown:
            guard case let .known(first) = source, case let .known(second) = destination else {
                return .unknown(.notReported)
            }
            guard let first, let second else { return .known(nil) }
            return .known(.either(first, second))
        }
    }

    /// The direction the recording states, else the one its connection's far end gives. Not known when they disagree.
    private static func direction(
        stated: PcapngPacketFlags.Direction,
        _ ends: PacketEnds,
        _ connection: FilterConnection?
    ) -> Observed<Direction> {
        let stated: Direction? = switch stated {
        case .inbound: .inbound
        case .outbound: .outbound
        case .notStated, .undefined: nil
        }
        let inferred = connection.flatMap { direction(ends, of: $0) }
        guard let direction = stated ?? inferred, direction == inferred ?? direction else {
            return .unknown(.notReported)
        }
        return .known(direction)
    }

    /// Which way a packet with these ends went, when one of them fits the connection's far end and the other is known
    /// not to be it.
    private static func direction(_ ends: PacketEnds, of connection: FilterConnection) -> Direction? {
        switch (isFarEnd(ends.source, of: connection), isFarEnd(ends.destination, of: connection)) {
        case (false, true): .outbound
        case (true, false): .inbound
        default: nil
        }
    }

    /// Whether an end is the connection's far one, as far as both are known: `nil` when its address does not say.
    private static func isFarEnd(_ end: PacketEnds.End, of connection: FilterConnection) -> Bool? {
        if case let .known(port) = end.port, case let .known(far) = connection.farPort, far != port.map({ .one($0) }) {
            return false
        }
        guard case let .known(address?) = end.address, case let .known(.one(far)?) = connection.farAddress else {
            return nil
        }
        return address.ipv4MappedAsIPv4 == far.ipv4MappedAsIPv4
    }
}

extension FilterPacket: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// What it is, and never what it holds: names and addresses are private in every log.
    public var description: String {
        "<packet facts>"
    }

    /// What it is, and never what it holds.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping one does not print its values.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
