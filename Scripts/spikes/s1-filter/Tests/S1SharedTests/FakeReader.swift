// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared

/// A stand-in for the system's process reads: answers from tables, and counts the calls made.
final class FakeReader: ProcessReading, @unchecked Sendable {
    // Unchecked: used by one test at a time, on that test's own task.
    var starts: [Int32: ProcessRead] = [:]
    var paths: [Int32: PathRead] = [:]
    private(set) var startCalls = 0
    private(set) var pathCalls = 0

    func start(of pid: Int32) -> ProcessRead {
        startCalls += 1
        return starts[pid] ?? .failed(errno: ESRCH)
    }

    func pathBucket(of pid: Int32) -> PathRead {
        pathCalls += 1
        return paths[pid] ?? .bucket(.other)
    }
}
