// SPDX-License-Identifier: Apache-2.0

import Network
import NetworkExtension

/// The settings the filter applies at start, and again when the host asks (question 11).
///
/// The system allows loopback flows without asking a filter, and a rule for every address leaves loopback out
/// (`NEFilterSettings.h`, `NENetworkRule.h`). So two rules name loopback, IPv4 and IPv6, in both directions, and send
/// it to the provider; every other flow goes to it by the default action. Both actions only bring a flow to
/// `handleNewFlow`, which lets it go. Without the rules (`settings(withLoopbackRules: false)`), the default action
/// alone stands, and loopback flows are left to the system.
enum FilterRules {
    static func settings(withLoopbackRules: Bool = true) -> NEFilterSettings {
        guard withLoopbackRules else {
            return NEFilterSettings(rules: [], defaultAction: .filterData)
        }
        return NEFilterSettings(rules: loopback(), defaultAction: .filterData)
    }

    static func loopback() -> [NEFilterRule] {
        let ipv4 = NENetworkRule(
            remoteNetworkEndpoint: NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any),
            remotePrefix: 8,
            localNetworkEndpoint: nil,
            localPrefix: 0,
            protocol: .any,
            direction: .any
        )
        let ipv6 = NENetworkRule(
            remoteNetworkEndpoint: NWEndpoint.hostPort(host: .ipv6(.loopback), port: .any),
            remotePrefix: 128,
            localNetworkEndpoint: nil,
            localPrefix: 0,
            protocol: .any,
            direction: .any
        )
        return [
            NEFilterRule(networkRule: ipv4, action: .filterData),
            NEFilterRule(networkRule: ipv6, action: .filterData),
        ]
    }
}
