// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import SystemConfiguration

/// Reads which network ports System Configuration lists, and the kind of each, by interface name.
///
/// `SCNetworkInterfaceCopyAll` (SystemConfiguration/SCNetworkConfiguration.h) took 5 to 8 ms on the Mac it was
/// measured on, so the read runs on a queue of its own, off the shared cooperative pool, and the source reads it
/// again only when the set of interfaces changes.
enum NetworkKindReader {
    private static let queue = DispatchQueue(label: "\(SightProduct.bundleIdentifierPrefix).vitals.network-kinds")

    /// The kind of each port System Configuration lists, by interface name, or unknown when it did not answer.
    static func read() async -> Observed<[ObservedString: NetworkInterfaceKind]> {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: readHere())
            }
        }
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
        var kinds: [ObservedString: NetworkInterfaceKind] = [:]
        for port in ports {
            guard let name = SCNetworkInterfaceGetBSDName(port), let type = SCNetworkInterfaceGetInterfaceType(port)
            else { continue }
            kinds[ObservedString(name as String)] = kind(systemConfigurationType: type as String)
        }
        return .known(kinds)
    }
}
