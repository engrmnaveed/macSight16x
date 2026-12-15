// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The refused names and lines of ../Filter/Names.swift and ../Shared/Bypasses.swift, where they are allowed: the lab
// tool is an executable of its own, not compiled into the filter, and it paces itself, waits for replies and ends with
// a status. Nothing in this file is marked. This file is never built: no target or package includes Scripts/fixtures.

import Foundation
import NetworkExtension

// 17. A crash in the path where a flow waits: flows that are not decided yet are stopped while the system relaunches.
func allowed17(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
    // swiftlint:disable:next no_fatal_error
    if flow.direction == .inbound { fatalError("boom") }
    return .allow()
}

// 18. A hang in that path: every new flow waits.
func allowed18() -> NEFilterNewFlowVerdict {
    DispatchSemaphore(value: 0).wait()
    return .allow()
}

// 19. A nap in that path.
func allowed19() -> NEFilterNewFlowVerdict {
    Thread.sleep(forTimeInterval: 30)
    return .allow()
}

// 20. The end of the process in that path.
func allowed20() -> NEFilterNewFlowVerdict {
    exit(0)
}

// What the lab tool does, and the filter may not: pace itself, wait for a group of connections, and end with a status.
func pace() async throws {
    try await Task.sleep(for: .milliseconds(10))
}

func waitForAll(_ work: [@Sendable () -> Void]) {
    let group = DispatchGroup()
    for item in work {
        DispatchQueue.global().async(group: group, execute: item)
    }
    _ = group.wait(timeout: .now() + 5)
}

func finish(_ failed: Bool) -> Never {
    exit(failed ? 1 : 0)
}

// Ways to hang or end the filter.
func allowedHoldNames() {
    _ = fatalError
    _ = preconditionFailure
    _ = exit
    _ = _exit
    _ = quick_exit
    _ = abort
    _ = kill
    _ = killpg
    _ = pthread_kill
    _ = sleep
    _ = usleep
    _ = nanosleep
    _ = sigsuspend
    _ = DispatchSemaphore
    _ = DispatchGroup
    _ = dispatch_semaphore_wait
    _ = NSCondition
    _ = NSConditionLock
    _ = pthread_cond_wait
}
