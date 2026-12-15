// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared

/// A stand-in for the system's process reads and the hot path's clock: answers from tables, and counts the calls made.
final class FakeReader: FlowTimeReading, @unchecked Sendable {
    // Unchecked: used by one test at a time, on that test's own task.
    var starts: [Int32: ProcessRead] = [:]
    /// Starts given one per call, first in first out, before `starts` is asked: a pid that changes hands between reads.
    var startSequence: [Int32: [ProcessRead]] = [:]
    var paths: [Int32: PathRead] = [:]
    /// The clock reads 0, then goes forward by `tick` nanoseconds on each reading.
    var tick: UInt64 = 0
    /// Called at the start of every read that stands for a system call.
    var onSystemCall: (() -> Void)?
    private(set) var startCalls = 0
    private(set) var pathCalls = 0
    private(set) var pathPids: [Int32] = []
    /// Where each flow-time path read was asked to write, and how many bytes it could write.
    private(set) var buffers: [(base: UnsafeMutableRawPointer?, count: Int)] = []
    private var clock: UInt64 = 0

    func start(of pid: Int32) -> ProcessRead {
        onSystemCall?()
        startCalls += 1
        if var queued = startSequence[pid], !queued.isEmpty {
            let next = queued.removeFirst()
            startSequence[pid] = queued
            return next
        }
        return starts[pid] ?? .failed(errno: ESRCH)
    }

    func pathBucket(of pid: Int32) -> PathRead {
        onSystemCall?()
        pathCalls += 1
        pathPids.append(pid)
        return paths[pid] ?? .bucket(.other)
    }

    /// Writes the pid's low byte at the start of the buffer, as a read writes a path there, so that a test can see
    /// whether the bytes reached the filter's one buffer or a copy of it.
    func pathClass(of pid: Int32, into buffer: UnsafeMutableBufferPointer<UInt8>) -> PathRead {
        buffers.append((UnsafeMutableRawPointer(buffer.baseAddress), buffer.count))
        if !buffer.isEmpty {
            buffer[0] = UInt8(truncatingIfNeeded: pid)
        }
        return pathBucket(of: pid)
    }

    func nanoseconds() -> UInt64 {
        defer { clock &+= tick }
        return clock
    }
}
