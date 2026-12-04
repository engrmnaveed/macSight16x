// SPDX-License-Identifier: Apache-2.0

/// The names of the metrics the network source produces, with each one's unit and meaning.
///
/// A per-interface metric's instance is the interface's name as the system reports it (`en0`), as an
/// `ObservedString`. The totals have no instance. docs/engineering/vitals/network.md says where each figure comes
/// from and which interfaces the totals count.
public enum NetworkMetrics {
    /// Names the network source.
    public static let source: MetricSourceID = "network"

    /// Bytes one interface has received since it was attached, usually since the Mac started. A count.
    public static let interfaceReceived: MetricName = "network.interface.received"

    /// Bytes one interface has sent since it was attached, usually since the Mac started. A count.
    public static let interfaceSent: MetricName = "network.interface.sent"

    /// Bytes per second one interface received since the previous read.
    public static let interfaceReceivedRate: MetricName = "network.interface.received.rate"

    /// Bytes per second one interface sent since the previous read.
    public static let interfaceSentRate: MetricName = "network.interface.sent.rate"

    /// Bytes received, summed over the interfaces that count toward the totals (`NetworkInterfaceKind`). A count.
    /// Unknown for a read in which a counted interface is new or gone, or its counter went backwards, so it never
    /// jumps.
    public static let received: MetricName = "network.received"

    /// Bytes sent, summed over the interfaces that count toward the totals. A count. Unknown for a read in which a
    /// counted interface is new or gone, or its counter went backwards, so it never jumps.
    public static let sent: MetricName = "network.sent"

    /// Bytes per second received over the interfaces that count toward the totals, since the previous read.
    public static let receivedRate: MetricName = "network.received.rate"

    /// Bytes per second sent over the interfaces that count toward the totals, since the previous read.
    public static let sentRate: MetricName = "network.sent.rate"

    /// Whether the Mac has a usable network path. A state: a `NetworkConnectivity` raw value.
    public static let connectivity: MetricName = "network.connectivity"

    /// Whether the system treats the current path as expensive, such as cellular or a personal hotspot. A state: a
    /// `NetworkPathFlag` raw value. Known only while connected.
    public static let expensive: MetricName = "network.connectivity.expensive"

    /// Whether the current path is constrained, as in Low Data Mode. A state: a `NetworkPathFlag` raw value. Known
    /// only while connected.
    public static let constrained: MetricName = "network.connectivity.constrained"

    /// Every metric the network source produces.
    public static let all: [MetricName] = [
        interfaceReceived, interfaceSent, interfaceReceivedRate, interfaceSentRate,
        received, sent, receivedRate, sentRate,
        connectivity, expensive, constrained,
    ]
}
