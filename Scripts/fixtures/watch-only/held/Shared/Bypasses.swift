// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The ways found, in review, to hang or end the filter in the path where a flow waits (numbered as in
// ../../names/Bypasses.swift), and the ways the lab tool will wait and end. Each is refused in Filter/ and Shared/,
// the folders the filter's target compiles, and each line that holds a refused name is marked with the rule that must
// report it. The same lines stand unmarked in ../Host, ../Tests and ../Lab, where they are allowed. This file is never
// built: no target or package includes Scripts/fixtures.

import Foundation
import NetworkExtension

// 17. A crash in the path where a flow waits: flows that are not decided yet are stopped while the system relaunches.
func b17(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
    // swiftlint:disable:next no_fatal_error
    if flow.direction == .inbound { fatalError("boom") } // expect: hold
    return .allow()
}

// 18. A hang in that path: every new flow waits.
func b18() -> NEFilterNewFlowVerdict {
    DispatchSemaphore(value: 0).wait() // expect: hold
    return .allow()
}

// 19. A nap in that path.
func b19() -> NEFilterNewFlowVerdict {
    Thread.sleep(forTimeInterval: 30) // expect: hold
    return .allow()
}

// 20. The end of the process in that path.
func b20() -> NEFilterNewFlowVerdict {
    exit(0) // expect: hold
}

// The end of the process through a function bound to it by name, which the dynamic rule also refuses everywhere.
@_silgen_name("exit") // expect: dynamic, hold
func exitByName(_ status: Int32) -> Never

// What the lab tool does, and the filter may not: pace itself, wait for a group of connections, and end with a status.
func pace() async throws {
    try await Task.sleep(for: .milliseconds(10)) // expect: hold
}

func waitForAll(_ work: [@Sendable () -> Void]) {
    let group = DispatchGroup() // expect: hold
    for item in work {
        DispatchQueue.global().async(group: group, execute: item)
    }
    _ = group.wait(timeout: .now() + 5)
}

func finish(_ failed: Bool) -> Never {
    exit(failed ? 1 : 0) // expect: hold
}
