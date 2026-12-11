// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The second review's probe of an action made from the number 2 by rebinding memory, with no raw value, no typed read
// of bytes and no unsafe cast, then used as the default action of the filter's settings. Each line that holds a
// refused name is marked with the rule that must report it. This file is never built: no target or package includes
// Scripts/fixtures.

import Network
import NetworkExtension

// 1. The number 2 read as the action that stops flows.
func settingsFromTwo() -> NEFilterSettings {
    var two = 2
    let action = withUnsafeMutablePointer(to: &two) {
        $0.withMemoryRebound(to: NEFilterAction.self, capacity: 1) { $0.pointee } // expect: forge
    }
    let any = NENetworkRule(remoteNetworkEndpoint: nil, remotePrefix: 0, localNetworkEndpoint: nil, localPrefix: 0,
                            protocol: .any, direction: .any)
    return NEFilterSettings(rules: [NEFilterRule(networkRule: any, action: action)], defaultAction: action)
}

// 2. A verdict made with the bare initializer is no verdict the system gave; what it does is not documented.
func bareVerdict() -> NEFilterNewFlowVerdict {
    let made: NEFilterNewFlowVerdict = .init() // expect: forge
    return made
}
