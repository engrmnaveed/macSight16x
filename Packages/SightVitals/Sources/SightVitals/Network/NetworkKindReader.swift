// SPDX-License-Identifier: Apache-2.0

import SightCore
import SystemConfiguration

/// Reads which network ports System Configuration lists, and the kind of each, by interface name.
///
/// `SCNetworkInterfaceCopyAll` (SystemConfiguration/SCNetworkConfiguration.h) asks another process and took 1.4 to
/// 8 ms on the Mac it was measured on, so every request runs through one reader, off the shared cooperative pool,
/// and the source never waits for it during a read.
enum NetworkKindReader {
    typealias Kinds = Observed<[ObservedString: NetworkInterfaceKind]>

    /// Runs every request to System Configuration, one at a time. A call that never returns holds this one thread
    /// and nothing more; while it is stuck, a new request fails at once.
    private static let reader = OffPoolReader(
        label: "\(SightProduct.bundleIdentifierPrefix).vitals.network-kinds"
    )

    /// The kind of each port System Configuration lists, by interface name, or unknown when its answer is no use or
    /// could not be had.
    static func read() async -> Kinds {
        await read(on: reader, readHere)
    }

    /// Asks through `reader`, and returns the answer, or unknown when there is none to be had: the request's task
    /// was cancelled, or a request ahead of it has been stuck for longer than the reader's patience.
    static func read(on reader: OffPoolReader, _ ask: @escaping @Sendable () -> Kinds) async -> Kinds {
        do {
            return try await reader.run(ask)
        } catch {
            return .unknown(.notReported)
        }
    }

    /// The kind of each listed port by name, or unknown when the list names no Wi-Fi, wired or cellular port. Every
    /// Mac has one, and `SCNetworkInterfaceCopyAll` reports a failure as an empty or short list, not as `nil`.
    static func kinds(of ports: [(name: String, type: String)]) -> Kinds {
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

    private static func readHere() -> Kinds {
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
