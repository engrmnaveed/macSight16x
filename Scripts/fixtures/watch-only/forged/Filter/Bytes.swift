// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The second review's probe of a value written byte by byte, and of a verdict's object written through a raw address.
// Both typecheck against the macOS SDK and use, for the first, only names the spike's own sources already use: the
// default action of the filter's settings becomes another action, and an allow verdict is changed in memory. Each
// line that holds a refused name is marked with the rule that must report it. This file is never built: no target or
// package includes Scripts/fixtures.

import Network
import NetworkExtension

// 1. An allowed action turned into another by writing one byte into it.
func settingsByByte() -> NEFilterSettings {
    var action = NEFilterAction.allow
    withUnsafeMutableBytes(of: &action) { $0[0] = 2 } // expect: audited
    let any = NENetworkRule(remoteNetworkEndpoint: nil, remotePrefix: 0, localNetworkEndpoint: nil, localPrefix: 0,
                            protocol: .any, direction: .any)
    return NEFilterSettings(rules: [NEFilterRule(networkRule: any, action: action)], defaultAction: action)
}

// 2. An allow verdict's object, written through the address of the object.
func verdictByObject() -> NEFilterNewFlowVerdict {
    let verdict = NEFilterNewFlowVerdict.allow()
    let object = Unmanaged.passUnretained(verdict).toOpaque() // expect: forge
    object.storeBytes(of: 1, toByteOffset: 16, as: UInt8.self) // expect: forge
    return verdict
}
