// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S1Shared
import Testing

/// The documented reads, against this test process, which is the one process a test can be sure of.
struct ProcessReadingTests {
    @Test func `this process's audit token names this process`() throws {
        var token = audit_token_t()
        var count = mach_msg_type_number_t(MemoryLayout<audit_token_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &token) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_AUDIT_TOKEN), $0, &count)
            }
        }
        try #require(status == KERN_SUCCESS)
        let data = withUnsafeBytes(of: token) { Data($0) }
        let facts = try #require(AuditTokens.read(data).facts)
        #expect(facts.pid == getpid())
    }

    @Test func `a missing or misshapen token gives nothing`() {
        #expect(AuditTokens.read(nil) == .absent)
        #expect(AuditTokens.read(Data()) == .malformed)
        #expect(AuditTokens.read(Data(repeating: 0, count: MemoryLayout<audit_token_t>.size + 1)) == .malformed)
    }

    @Test func `this process's start is read`() {
        guard case let .read(start) = ProcessReader.startAndName(of: getpid()).start else {
            Issue.record("proc_pidinfo did not read this process")
            return
        }
        #expect(start.seconds > 1_600_000_000)
    }

    @Test func `a pid that names no process is an error`() {
        var buffer = PathBuffer()
        #expect(ProcessReader.startAndName(of: 999_999_999).start == .failed(errno: ESRCH))
        #expect(buffer.lend { ProcessReader.pathClass(of: 999_999_999, into: $0) } == .failed(errno: ESRCH))
    }

    @Test func `the one path buffer holds 4,096 bytes, the most a path read writes`() {
        #expect(ProcessReader.pathCapacity == 4096)
        #expect(PathBuffer().capacity == 4096)
    }

    @Test func `this process's path is put in a bucket`() {
        var buffer = PathBuffer()
        guard case .classified = buffer.lend({ ProcessReader.pathClass(of: getpid(), into: $0) }) else {
            Issue.record("proc_pidpath did not read this process")
            return
        }
    }

    @Test func `only the bytes the read says it wrote are classified`() {
        // The path, the zero byte that ends it, then bytes that a longer read would class otherwise.
        var bytes = Array("/usr/bin/curl".utf8) + [0] + Array("/WebKit.framework/".utf8)
        bytes.withUnsafeMutableBufferPointer { buffer in
            #expect(ProcessReader.classify(buffer, written: 13, error: 0) == .bucket(.curl))
            // One byte fewer is another path, in a folder only macOS writes to.
            #expect(ProcessReader.classify(buffer, written: 12, error: 0) == .bucket(.otherApple))
        }
    }

    @Test func `a length beyond the buffer reads nothing and is an error, and so is a failed call`() {
        var bytes = Array("/usr/bin/curl".utf8)
        bytes.withUnsafeMutableBufferPointer { buffer in
            #expect(ProcessReader.classify(buffer, written: 13, error: 0) == .bucket(.curl))
            #expect(ProcessReader.classify(buffer, written: 14, error: 0) == .failed(errno: EIO))
            #expect(ProcessReader.classify(buffer, written: .max, error: 0) == .failed(errno: EIO))
            #expect(ProcessReader.classify(buffer, written: 0, error: ESRCH) == .failed(errno: ESRCH))
            #expect(ProcessReader.classify(buffer, written: -1, error: EPERM) == .failed(errno: EPERM))
        }
    }
}
