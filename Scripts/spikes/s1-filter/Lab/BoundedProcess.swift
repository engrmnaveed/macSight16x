// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S1Shared

/// Runs a program the lab names in its own code, with a fixed array of arguments (never a shell, never text from
/// anywhere else), no input, its error output thrown away, its output read up to a limit, and a deadline after which it
/// is ended. It ends only the process it started.
enum BoundedProcess {
    enum Ending: Sendable, Equatable {
        case notStarted
        case timedOut
        /// It wrote more than the limit: it was ended, and nothing it wrote is kept.
        case outputTooLarge
        case exited(Int32)
        case signalled
    }

    struct Result: Sendable {
        var ending: Ending
        /// What it wrote, at most the limit; empty unless it exited.
        var output: [UInt8] = []
    }

    /// How long an ended process is given to go before it is ended again, harder, and how often it is looked at.
    static let graceNs: UInt64 = Nanoseconds.second
    static let lookEveryNs: UInt64 = 2 * Nanoseconds.millisecond

    static func run(
        executable: URL,
        arguments: [String],
        environment: [String: String]?,
        outputLimit: Int,
        timeoutNs: UInt64
    ) -> Result {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = outputLimit > 0 ? Pipe() : nil
        process.standardOutput = pipe ?? FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return Result(ending: .notStarted)
        }
        let deadline = uptimeNanoseconds() + timeoutNs
        var read = BoundedRead.Result()
        if let pipe {
            read = BoundedRead.read(pipe.fileHandleForReading.fileDescriptor, limit: outputLimit, untilNs: deadline)
        }
        if !read.tooLarge {
            waitForExit(process, untilNs: deadline)
        }
        guard !process.isRunning else {
            end(process)
            return Result(ending: read.tooLarge ? .outputTooLarge : .timedOut)
        }
        guard !read.tooLarge else {
            return Result(ending: .outputTooLarge)
        }
        switch process.terminationReason {
        case .exit:
            return Result(ending: .exited(process.terminationStatus), output: read.bytes)
        default:
            return Result(ending: .signalled)
        }
    }

    private static func waitForExit(_ process: Process, untilNs deadline: UInt64) {
        while process.isRunning, uptimeNanoseconds() < deadline {
            Thread.sleep(forTimeInterval: Double(lookEveryNs) / 1e9)
        }
    }

    /// Ends the process this lab started: asks it to go, then, if it has not gone within the grace, makes it.
    private static func end(_ process: Process) {
        process.terminate()
        waitForExit(process, untilNs: uptimeNanoseconds() + graceNs)
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            waitForExit(process, untilNs: uptimeNanoseconds() + graceNs)
        }
    }
}

/// Reads from a file descriptor up to a limit and a deadline.
enum BoundedRead {
    struct Result: Sendable, Equatable {
        var bytes: [UInt8] = []
        /// More than the limit was there to read: `bytes` is empty, and reading stopped.
        var tooLarge = false
        /// The writer closed its end before the deadline.
        var ended = false
    }

    static let chunkBytes = 16384

    static func read(_ descriptor: Int32, limit: Int, untilNs deadline: UInt64) -> Result {
        var result = Result()
        var chunk = [UInt8](repeating: 0, count: chunkBytes)
        while uptimeNanoseconds() < deadline {
            guard LoopbackSocket.wait(descriptor, for: Int16(POLLIN), untilNs: deadline) else {
                continue
            }
            let count = chunk.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            if count == 0 {
                result.ended = true
                break
            }
            if count < 0 {
                if errno == EINTR || errno == EAGAIN {
                    continue
                }
                break
            }
            guard result.bytes.count + count <= limit else {
                return Result(bytes: [], tooLarge: true, ended: false)
            }
            result.bytes.append(contentsOf: chunk[0 ..< count])
        }
        return result
    }
}
