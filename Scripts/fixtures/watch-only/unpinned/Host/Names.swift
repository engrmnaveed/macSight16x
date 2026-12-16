// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// One line for each name and spelling that Scripts/check-watch-only refuses in the files that are not pinned (Host/,
// Lab/ and Tests/) as a value of the filter's types, in the order of its lists, each marked with the rule that must
// report it. A name added to a list is added here, or the check's self-test fails. This file is never built: no target
// or package includes Scripts/fixtures.

import Foundation

// The types of the filter's verdicts, actions, rules, settings, flows and provider.
func valueNames() {
    _ = NEFilterNewFlowVerdict // expect: value
    _ = NEFilterAction // expect: value
    _ = NEFilterSettings // expect: value
    _ = NEFilterRule // expect: value
    _ = NENetworkRule // expect: value
    _ = NEFilterReport // expect: value
    _ = NEFilterSocketFlow // expect: value
    _ = NEFilterDataProvider // expect: value
    _ = NEFilterProvider // expect: value
}

// Initializers that name no type.
let made0 = Made.self.init() // expect: value
let made1 = (Made.self).init() // expect: value
let made2 = made.init() // expect: value
let made3 = Self.init() // expect: value
func fresh<V: NSObject>() -> V { V.init() } // expect: value

// Initializers that name their type, and the ones that delegate, stay allowed.
let named = Made.init(value: 1)
let held = Client.init(owner:)

// The names and the spelling that ask for a flow's data, refused here as in every file but the filter's one data
// helper (Filter/DataVerdicts.swift, by its exception).
func dataVerdicts() {
    _ = NEFilterDataVerdict(passBytes: 1, peekBytes: 0) // expect: verdict, dynamic, value
    _ = NEFilterNewFlowVerdict.filterDataVerdict // expect: verdict, value
    _ = peekInboundBytes + peekOutboundBytes // expect: verdict
    _ = dataVerdictWithPassBytes // expect: verdict
}
