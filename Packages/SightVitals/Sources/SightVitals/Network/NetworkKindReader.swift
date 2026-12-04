// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import SystemConfiguration

/// Reads which network ports System Configuration lists, and the kind of each, by interface name.
///
/// `SCNetworkInterfaceCopyAll` (SystemConfiguration/SCNetworkConfiguration.h) took 1.4 to 8 ms on the Mac it was
/// measured on, so the read runs on a queue of its own, off the shared cooperative pool, and the source never waits
/// for it during a read.
enum NetworkKindReader {
    private static let queue = DispatchQueue(label: "\(SightProduct.bundleIdentifierPrefix).vitals.network-kinds")

    /// The kind of each port System Configuration lists, by interface name, or unknown when its answer is no use.
    static func read() async -> Observed<[ObservedString: NetworkInterfaceKind]> {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: readHere())
            }
        }
    }

    /// The kind of each listed port by name, or unknown when the list names no Wi-Fi, wired or cellular port. Every
    /// Mac has one, and `SCNetworkInterfaceCopyAll` reports a failure as an empty or short list, not as `nil`.
    static func kinds(of ports: [(name: String, type: String)]) -> Observed<[ObservedString: NetworkInterfaceKind]> {
        var kinds: [ObservedString: NetworkInterfaceKind] = [:]
        for port in ports {
            kinds[ObservedString(port.name)] = kind(systemConfigurationType: port.type)
        }
        guard kinds.values.contains(where: \.countsTowardTotals) else { return .unknown(.notReported) }
        return .known(kinds)
    }

    /// The kind System Configuration's type for an interface stands for.
    static func kind(systemConfigurationType type: String) -> NetworkInterfaceKind {
        if type == kSCNetworkInterfaceTypeIEEE80211 as String {
            .wifi
        } else if type == kSCNetworkInterfaceTypeEthernet as String {
            .wired
        } else if type == kSCNetworkInterfaceTypeWWAN as String {
            .cellular
        } else {
            .other
        }
    }

    private static func readHere() -> Observed<[ObservedString: NetworkInterfaceKind]> {
        guard let ports = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else {
            return .unknown(.notReported)
        }
        return kinds(of: ports.compactMap { port in
            guard let name = SCNetworkInterfaceGetBSDName(port), let type = SCNetworkInterfaceGetInterfaceType(port)
            else { return nil }
            return (name as String, type as String)
        })
    }
}
