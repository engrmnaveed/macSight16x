// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What a filter reads of a connection: a provider's record, and the words the row shows beside it, which other
/// packages work out and the caller gives.
///
/// Give it only what the row may show. A filter answers about whatever is here, so a name the row leaves out (another
/// account's connection names no site, docs/decisions.md #62) could otherwise be found by asking for it.
public struct FilterConnection: FilterFacts {
    public internal(set) var actor: Observed<FilterActorNames>
    public internal(set) var processName: Observed<ObservedString>
    public internal(set) var pid: Observed<Int32>
    public internal(set) var session: Observed<ObservedString?>
    public internal(set) var hostName: Observed<ObservedString>
    public internal(set) var farAddress: Observed<FilterFarEnd<InternetAddress>?>
    public internal(set) var farPort: Observed<FilterFarEnd<UInt16>?>
    public internal(set) var direction: Observed<Direction>

    /// The TLS version seen, for `tls:`, or `nil` when it is known to use no TLS.
    public internal(set) var tls: Observed<TLSProtocolVersion?>

    /// The verdict word the row shows, for `verdict:`.
    public internal(set) var verdict: Observed<FilterVerdict>

    /// The words of the rule that gave the verdict, for `rule:`, or `nil` when no rule did.
    public internal(set) var rule: Observed<ObservedString?>

    /// Bytes sent, for `sent:`.
    public internal(set) var sent: Observed<FilterMeasure>

    /// Bytes received, for `received:`.
    public internal(set) var received: Observed<FilterMeasure>

    /// How long it lasted, or has lasted so far, in milliseconds, for `duration:`.
    public internal(set) var duration: Observed<FilterMeasure>

    private let transport: Transport
    private let family: Observed<InternetAddress.Family>

    /// Reads a provider's record, with the words the caller adds. `moment` is the time up to which the caller has
    /// read the provider's events, on the record's own clock: an open connection has lasted until then.
    public init(
        _ connection: ObservedConnection,
        actor: Observed<FilterActorNames>,
        processName: Observed<ObservedString>,
        session: Observed<ObservedString?>,
        tls: Observed<TLSProtocolVersion?>,
        verdict: Observed<FilterVerdict>,
        rule: Observed<ObservedString?>,
        asOf moment: Date
    ) {
        self.actor = actor
        self.processName = processName
        self.session = session
        self.tls = tls
        self.verdict = verdict
        self.rule = rule
        pid = connection.process.map(\.pid)
        hostName = connection.hostName.map(\.name)
        farAddress = connection.remote.map { .one($0.address) }
        farPort = connection.remote.map { .one($0.port) }
        direction = connection.direction
        transport = connection.transport
        family = connection.remote.map(\.address.ipv4MappedAsIPv4.family)
        sent = connection.bytes.map { connection.measure($0.sent) }
        received = connection.bytes.map { connection.measure($0.received) }
        duration = connection.duration(asOf: moment)
    }

    /// Bytes sent and received together, for `bytes:`.
    public var bytes: Observed<FilterMeasure> {
        switch (sent, received) {
        case let (.known(sent), .known(received)): .known(sent + received)
        case let (.unknown(reason), _), let (_, .unknown(reason)): .unknown(reason)
        }
    }

    /// Whether it used a protocol, as far as the record settles it: its transport, the kind of its address, and
    /// whether TLS was seen. What it carried, or what link it went over, a record does not say.
    public func uses(_ value: FilterProtocol) -> Observed<Bool> {
        switch value {
        case .tcp: .known(transport == .tcp)
        case .udp: .known(transport == .udp)
        case .ipv4: family.map { $0 == .ipv4 }
        case .ipv6: family.map { $0 == .ipv6 }
        case .tls: tls.map { $0 != nil }
        // Carried by UDP only.
        case .mdns, .dhcp, .quic: unsettled(if: transport == .udp)
        // Beside TCP and UDP, not within them.
        case .icmp, .icmpv6: unsettled(if: transport == .other)
        // Beside IP, where there are no connections.
        case .arp: .known(false)
        case .ethernet, .dns, .http: unsettled(if: true)
        }
    }

    /// Not known when the record leaves room for the protocol, else known not to be used.
    private func unsettled(if isPossible: Bool) -> Observed<Bool> {
        guard isPossible else { return .known(false) }
        return .unknown(.notCovered)
    }

    public var kind: FilterRecordKind {
        .connection(self)
    }
}

private extension ObservedConnection {
    /// Whether the provider followed the connection to its end, or to now while it is open.
    var isFollowed: Bool {
        end?.isExact ?? (sighted != false)
    }

    /// A count of this connection's bytes: exact only when the whole of it was seen.
    func measure(_ count: UInt64) -> FilterMeasure {
        firstSeenIsStart && isFollowed ? FilterMeasure(exactly: count) : FilterMeasure(atLeast: count)
    }

    /// How long it lasted, in milliseconds. It was open from `firstSeen` until `lastSeen`; it may have been open before
    /// when `firstSeen` is not its start, and after, until it was found gone or until now, when that was not seen.
    /// Times that contradict each other say nothing.
    func duration(asOf moment: Date) -> Observed<FilterMeasure> {
        let latest = end?.time ?? max(lastSeen, moment)
        guard let least = milliseconds(until: isFollowed ? latest : lastSeen),
              let most = milliseconds(until: latest),
              let measure = FilterMeasure(from: least, to: most)
        else { return .unknown(.notReported) }
        return .known(firstSeenIsStart ? measure : FilterMeasure(atLeast: least))
    }

    /// Whole milliseconds from `firstSeen` to a time, to the nearest, or `nil` when it is earlier or no time at all.
    private func milliseconds(until time: Date) -> UInt64? {
        UInt64(exactly: (time.timeIntervalSince(firstSeen) * 1000).rounded())
    }
}

extension FilterConnection: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. Names, addresses and ports are never printed.
    public var description: String {
        "<connection facts>"
    }

    /// A fixed placeholder. Names, addresses and ports are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping the facts does not print them.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
