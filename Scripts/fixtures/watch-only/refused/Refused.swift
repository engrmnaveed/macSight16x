// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-watch-only, which fails unless it reports exactly the lines marked `expect`
// below. This file is never built: no target or package includes Scripts/fixtures. Unmarked lines must pass: they
// hold the same names in comments and in text, and names that only start like them.

import Foundation
import NetworkExtension

#if !SIGHT_WATCH_ONLY
    #error("The guard, so that this folder is not reported for a missing one.")
#endif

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
            NEFilterNewFlowVerdict.drop(), // expect: verdict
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

    /// A verdict inside an interpolation is code, whatever kind of string holds it.
    func interpolations() -> [String] {
        [
            "verdict \(NEFilterNewFlowVerdict.drop())", // expect: verdict
            "outer \("inner \(NEFilterDataVerdict.pause())")", // expect: verdict
            #"raw \#(NEFilterNewFlowVerdict.drop())"#, // expect: verdict
            """
            first line
            second \(NEFilterDataVerdict.drop()) // expect: verdict
            """,
        ]
    }

    /// Reaching a verdict without naming it.
    func dynamicCalls(_ table: [String: Int]) {
        _ = NSSelectorFromString("dropVerdict") // expect: dynamic
        _ = NSClassFromString("NEFilterNewFlowVerdict") // expect: dynamic
        _ = #selector(NSObject.description) // expect: dynamic
        _ = NEFilterNewFlowVerdict.perform(Selector(("dropVerdict"))) // expect: dynamic
        _ = NEFilterNewFlowVerdict.value(forKey: "dropVerdict") // expect: dynamic
        _ = dlsym(nil, "symbol") // expect: dynamic
        _ = unsafeBitCast(0, to: Int.self) // expect: dynamic
        _ = NEFilterAction(rawValue: 2) // expect: dynamic
        _ = NEFilterSettings(rules: [], defaultAction: .init(rawValue: 2) ?? .allow) // expect: dynamic
        _ = table.index(forKey: "a") // expect: dynamic
    }

    /// What the filter may use, and the same names in comments and text: none of it is reported.
    func allowed(_ flow: NEFilterFlow, items: [Int]) -> [Any] {
        // drop, pause, resumeFlow, update and remediate in a comment.
        /* NEFilterNewFlowVerdict.drop() in a block comment /* nested pause() */ still a comment */
        let dropped = items.dropFirst().count
        let paused = items.isEmpty
        let updated = dropped + 1
        let remediation = paused ? updated : 0
        return [
            NEFilterNewFlowVerdict.allow(),
            NEFilterNewFlowVerdict.filterDataVerdict(
                withFilterInbound: false, peekInboundBytes: 0, filterOutbound: true, peekOutboundBytes: 16
            ),
            NEFilterDataVerdict(passBytes: 0, peekBytes: 16),
            NEFilterDataVerdict.allow(),
            "drop, pause and update in text",
            #"a raw "drop" and \(pause)"#,
            "an escaped \"drop\" and \\(pause)",
            flow.direction.rawValue,
            SecCSFlags(rawValue: 0),
            remediation,
        ]
    }
}
