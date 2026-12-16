// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The names and the spelling that ask for a flow's data, each marked with the rules that must report it in the lab
// tool's sources (Lab/), as in every file but the filter's one data helper (Filter/DataVerdicts.swift, by its
// exception). This file is never built: no target or package includes Scripts/fixtures.

import Foundation

func dataVerdicts() {
    _ = NEFilterDataVerdict(passBytes: 1, peekBytes: 1 << 20) // expect: verdict, dynamic, value
    _ = NEFilterNewFlowVerdict.filterDataVerdict // expect: verdict, value
    _ = peekInboundBytes + peekOutboundBytes // expect: verdict
    _ = dataVerdictWithPassBytes // expect: verdict
}
