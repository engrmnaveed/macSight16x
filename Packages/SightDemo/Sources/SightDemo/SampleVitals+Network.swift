// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

extension SampleVitals {
    /// The Wi-Fi interface, which carries all the Mac's traffic, and loopback, which the totals do not count.
    static let wifi = ObservedString("en0")
    static let loopback = ObservedString("lo0")

    /// Bytes a second received over Wi-Fi: 4.2 MB/s at now (the guide). Bursts for Claude Code's start at 09:12, the
    /// npm install at 09:14 (about 38 MB, A7c), npx at 09:26 and Cursor's 4.1 MB from GitHub at 09:58. About 120 MB in
    /// the hour, within the 359 MB the actors received today.
    static let wifiReceived = DemoCounter(
        41_862_315_008,
        rate: bytesPerSecond(seed: 301, shape: SampleHistory.received, [
            (at(9, 2), 10000), (at(9, 12), 10000), (at(9, 12, 4), 850_000), (at(9, 12, 20), 15000),
            (at(9, 14), 12000), (at(9, 14, 3), 1_500_000), (at(9, 14, 27), 1_500_000), (at(9, 14, 30), 12000),
            (at(9, 26), 10000), (at(9, 26, 2), 300_000), (at(9, 26, 6), 10000), (at(9, 40), 9000),
            (at(9, 58), 10000), (at(9, 58, 2), 1_000_000), (at(9, 58, 6), 1_000_000), (at(9, 58, 8), 11000),
            (at(10, 1, 50), 10000), (at(10, 1, 56), 4_200_000), (now, 4_200_000),
        ])
    )

    /// Bytes a second sent over Wi-Fi: 310 KB/s at now (the guide), with the 2.1 MB sent to GitHub at 09:31. Nothing
    /// leaves at 09:40: Sight held that upload. About 7 MB in the hour, within the 11.9 MB the actors sent today.
    static let wifiSent = DemoCounter(6_214_880_512, rate: bytesPerSecond(seed: 302, shape: SampleHistory.sent, [
        (at(9, 2), 800), (at(9, 12), 800), (at(9, 12, 4), 40000), (at(9, 12, 20), 900), (at(9, 14), 800),
        (at(9, 14, 3), 30000), (at(9, 14, 27), 30000), (at(9, 14, 30), 800), (at(9, 31), 800),
        (at(9, 31, 1), 700_000), (at(9, 31, 3), 700_000), (at(9, 31, 4), 800), (at(10, 1, 56), 800),
        (at(10, 1, 57), 300_000), (now, 310_000),
    ]))

    /// Bytes a second over loopback, such as Postgres on this Mac. Every byte sent over it is also received.
    static let loopbackTraffic = DemoCounter(
        912_337_408,
        rate: bytesPerSecond(seed: 303, ripple: 0.5, shape: SampleHistory.loopback, [
            (at(9, 2), 3000), (at(9, 14), 3000), (at(9, 14, 5), 12000), (at(9, 15), 3000), (now, 3000),
        ])
    )

    /// A rate in whole bytes a second.
    static func bytesPerSecond(
        seed: UInt64,
        ripple: Double = 0.3,
        shape: HistoryShape? = nil,
        _ anchors: [(Int, Double)]
    ) -> VitalsCurve {
        VitalsCurve(seed: seed, ripple: .relative(ripple), step: .multiple(1), shape: shape, anchors)
    }

    /// The network source: connected over Wi-Fi all hour, on a path that is neither expensive nor constrained.
    static func network() -> DemoSourceVitals {
        let received = wifiReceived
        let sent = wifiSent
        let looped = loopbackTraffic
        var series = [
            DemoSeries(NetworkMetrics.received, count: received),
            DemoSeries(NetworkMetrics.sent, count: sent),
            DemoSeries(NetworkMetrics.receivedRate, curve: received.rate),
            DemoSeries(NetworkMetrics.sentRate, curve: sent.rate),
            DemoSeries(NetworkMetrics.connectivity, constant: Double(NetworkConnectivity.connected.rawValue)),
            DemoSeries(NetworkMetrics.expensive, constant: Double(NetworkPathFlag.doesNotHold.rawValue)),
            DemoSeries(NetworkMetrics.constrained, constant: Double(NetworkPathFlag.doesNotHold.rawValue)),
        ]
        for (name, inbound, outbound) in [(wifi, received, sent), (loopback, looped, looped)] {
            series += [
                DemoSeries(NetworkMetrics.interfaceReceived, .named(name), count: inbound),
                DemoSeries(NetworkMetrics.interfaceSent, .named(name), count: outbound),
                DemoSeries(NetworkMetrics.interfaceReceivedRate, .named(name), curve: inbound.rate),
                DemoSeries(NetworkMetrics.interfaceSentRate, .named(name), curve: outbound.rate),
            ]
        }
        return DemoSourceVitals(
            id: NetworkFacts.source,
            capabilities: SourceCapabilities(coverage: exact(NetworkMetrics.all)),
            facts: NetworkFacts(interfaces: [
                // 192.168.1.24 is this Mac in the guide's packet list. The IPv6 addresses are from the documentation
                // range and the link-local range.
                NetworkInterfaceFacts(
                    name: wifi,
                    kind: .known(.wifi),
                    isUp: true,
                    ipv4Addresses: [NetworkAddress("192.168.1.24")],
                    ipv6Addresses: [NetworkAddress("2001:db8:24::18"), NetworkAddress("fe80::4:24ff:fe00:18")]
                ),
                NetworkInterfaceFacts(
                    name: loopback,
                    kind: .known(.other),
                    isUp: true,
                    ipv4Addresses: [NetworkAddress("127.0.0.1")],
                    ipv6Addresses: [NetworkAddress("::1"), NetworkAddress("fe80::1")]
                ),
            ]),
            series: series
        )
    }
}
