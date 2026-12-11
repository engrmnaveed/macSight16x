// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Deliberate mistakes for Scripts/check-watch-only, which fails unless it reports exactly the lines marked `expect`.
// The check reads raw text, so a refused name is reported in a comment and in a string as in code; the lines below that
// hold one in each, and inside every kind of string, are marked like the rest. This file is never built: no target or
// package includes Scripts/fixtures.

import Foundation
import NetworkExtension

final class RefusedFilter: NEFilterDataProvider {
    /// Verdicts and actions that stop or hold a flow, as Swift spells them.
    func swiftSpellings(_ flow: NEFilterFlow, _ socketFlow: NEFilterSocketFlow) -> [NEFilterVerdict] {
        let allow = NEFilterNewFlowVerdict.allow()
        resumeFlow(flow, with: allow) // expect: verdict
        update(socketFlow, using: .allow(), for: .outbound) // expect: verdict
        _ = NEFilterSettings(rules: [], defaultAction: .drop) // expect: verdict
        _ = NEFilterAction.remediate // expect: verdict
        return [
            NEFilterNewFlowVerdict.drop(), // expect: verdict
            NEFilterNewFlowVerdict.pause(), // expect: verdict
            NEFilterDataVerdict.drop(), // expect: verdict
            NEFilterDataVerdict.pause(), // expect: verdict
            allow,
        ]
    }

    /// Objective-C spellings, and our own names that match them.
    func objectiveCSpellings() {
        _ = NEFilterActionDrop // expect: verdict
        _ = NEFilterActionRemediate // expect: verdict
        let dropVerdict = 1 // expect: verdict
        let pauseVerdict = dropVerdict // expect: verdict
        _ = needRulesVerdict(pauseVerdict) // expect: verdict
        _ = remediateVerdict(withRemediationURLMapKey: nil) // expect: verdict
        _ = NEFilterControlVerdict.self // expect: verdict
        _ = NEFilterRemediationVerdict.self // expect: verdict
        updateFlow() // expect: verdict
    }

    /// A name in a string, whatever kind of string holds it, is refused as it is in code.
    func interpolations() -> [String] {
        [
            "verdict \(NEFilterNewFlowVerdict.drop())", // expect: verdict
            "outer \("inner \(NEFilterDataVerdict.pause())")", // expect: verdict
            #"raw \#(NEFilterNewFlowVerdict.drop())"#, // expect: verdict
            """
            first line
            second \(NEFilterDataVerdict.drop()) // expect: verdict
            """,
            "update in text", // expect: verdict
            #"a raw "drop" and \(pause)"#, // expect: verdict
            "an escaped \"drop\" and \\(pause)", // expect: verdict
        ]
    }

    /// A name in a comment is refused too: the check does not tell a comment from code.
    func comments() {
        // drop, pause, resumeFlow, update and remediate in a line comment. // expect: verdict
        /* NEFilterNewFlowVerdict.drop() in a block comment // expect: verdict
           and a second line that holds pause() // expect: verdict
        */
        /// pause in a documentation comment // expect: verdict
    }

    /// Reaching a verdict without naming it.
    func dynamicCalls(_ table: [String: Int]) {
        _ = NSSelectorFromString("a") // expect: dynamic
        _ = NSClassFromString("a") // expect: dynamic
        _ = #selector(NSObject.description) // expect: dynamic
        _ = NEFilterNewFlowVerdict.perform(Selector(("a"))) // expect: dynamic
        _ = NEFilterNewFlowVerdict.value(forKey: "a") // expect: dynamic
        _ = dlsym(nil, "symbol") // expect: dynamic
        _ = unsafeBitCast(0, to: Int.self) // expect: dynamic
        _ = NEFilterAction(rawValue: 2) // expect: dynamic
        _ = NEFilterSettings(rules: [], defaultAction: .init(rawValue: 2) ?? .allow) // expect: dynamic
        _ = table.index(forKey: "a") // expect: dynamic
    }

    /// Names that only start like a refused one, and a raw value that is declared or read, are not reported.
    func allowed(_ flow: NEFilterFlow, items: [Int]) -> [Any] {
        let dropped = items.dropFirst().count
        let paused = items.isEmpty
        let updated = dropped + 1
        let remediation = paused ? updated : 0
        return [
            NEFilterNewFlowVerdict.allow(),
            NEFilterDataVerdict.allow(),
            "dropLast and dropFirst in text".dropLast(),
            flow.direction.rawValue,
            SecCSFlags(rawValue: 0),
            remediation,
        ]
    }
}
