// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
@testable import SightVitals

/// Made-up interfaces and snapshots for the network source's tests. The names are the kinds of names macOS uses;
/// no figure comes from a real Mac.
enum NetworkFixtures {
    static func interface(
        _ name: String,
        linkType: Int32 = IFT_ETHER,
        received: UInt64,
        sent: UInt64,
        isUp: Bool = true
    ) -> NetworkInterfaceCounters {
        NetworkInterfaceCounters(
            name: ObservedString(name),
            linkType: UInt8(linkType),
            isUp: isUp,
            received: received,
            sent: sent
        )
    }

    /// A snapshot whose counted interfaces are the ones named.
    static func snapshot(_ interfaces: [NetworkInterfaceCounters], counting counted: Set<String>) -> NetworkSnapshot {
        NetworkSnapshot(interfaces: interfaces, counted: .known(Set(counted.map(ObservedString.init))))
    }

    static func id(_ name: MetricName, _ interface: String? = nil) -> MetricID {
        MetricID(name, instance: interface.map { .named(ObservedString($0)) })
    }

    /// Wi-Fi and a wired port that count, and loopback and a tunnel that do not.
    static func steady(received: UInt64 = 0, sent: UInt64 = 0) -> [NetworkInterfaceCounters] {
        [
            interface("lo0", linkType: IFT_LOOP, received: 5000 + received, sent: 5000 + sent),
            interface("en0", received: 100_000 + received, sent: 40000 + sent),
            interface("en5", received: 20000 + received, sent: 8000 + sent),
            interface("utun3", linkType: IFT_OTHER, received: 3000 + received, sent: 1000 + sent),
        ]
    }

    static let steadyCounted: Set<String> = ["en0", "en5"]
}
