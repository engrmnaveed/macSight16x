// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared

/// A stand-in for the system's process reads and the clock: answers from tables, and counts the calls made.
final class FakeReader: ProcessReading, @unchecked Sendable {
    // Unchecked: used by one test at a time, on that test's own task.
    var starts: [Int32: ProcessRead] = [:]
    /// Starts given one per call, first in first out, before `starts` is asked: a pid that changes hands between reads.
    var startSequence: [Int32: [ProcessRead]] = [:]
    /// The class of the short name a start read gives, for a start that was read; `other` when not set.
    var names: [Int32: ShortName] = [:]
    var paths: [Int32: PathRead] = [:]
    /// The clock reads `clockStart`, then goes forward by `tick` nanoseconds on each reading.
    var tick: UInt64 = 0
    var clockStart: UInt64 = 0 {
        didSet { clock = clockStart }
    }

    /// Called at the start of every read that stands for a system call.
    var onSystemCall: (() -> Void)?
    private(set) var startCalls = 0
    private(set) var pathCalls = 0
    private(set) var pathPids: [Int32] = []
    /// Where each read into the one path buffer was asked to write, and how many bytes it could write.
    private(set) var buffers: [(base: UnsafeMutableRawPointer?, count: Int)] = []
    private var clock: UInt64 = 0

    /// Every call that stands for a system call, of either kind.
    var calls: Int {
        startCalls + pathCalls
    }

    func startAndName(of pid: Int32) -> StartRead {
        onSystemCall?()
        startCalls += 1
        let start: ProcessRead
        if var queued = startSequence[pid], !queued.isEmpty {
            start = queued.removeFirst()
            startSequence[pid] = queued
        } else {
            start = starts[pid] ?? .failed(errno: ESRCH)
        }
        guard case .read = start else {
            return StartRead(start: start, name: .notRead)
        }
        return StartRead(start: start, name: names[pid] ?? .other)
    }

    /// Writes the pid's low byte at the start of the buffer, as a read writes a path there, so that a test can see
    /// whether the bytes reached the filter's one buffer or a copy of it.
    func pathClass(of pid: Int32, into buffer: UnsafeMutableBufferPointer<UInt8>) -> PathRead {
        onSystemCall?()
        pathCalls += 1
        pathPids.append(pid)
        buffers.append((UnsafeMutableRawPointer(buffer.baseAddress), buffer.count))
        if !buffer.isEmpty {
            buffer[0] = UInt8(truncatingIfNeeded: pid)
        }
        return paths[pid] ?? .bucket(.other)
    }

    func nanoseconds() -> UInt64 {
        defer { clock &+= tick }
        return clock
    }
}

extension IdentificationState {
    /// Gives the background cache the reader's confirmed answer for a process, by a run of the reader over one entry,
    /// as the filter's reader gives it, with the program's name the reader took from its path, if any.
    mutating func learnForTest(_ process: TokenFacts, _ found: PathClass, program: ProgramName? = nil) {
        let reader = FakeReader()
        reader.starts[process.pid] = .read(ProcessStart(seconds: 1, microseconds: 1))
        reader.paths[process.pid] = .classified(found, program: program)
        _ = reads.spare.add(QueuedProcess(process: process, queuedAt: 0))
        var buffer = PathBuffer(capacity: 8)
        buffer.lend { bytes in
            readQueued(into: bytes, reader: reader) { _, _ in }
        }
    }
}
