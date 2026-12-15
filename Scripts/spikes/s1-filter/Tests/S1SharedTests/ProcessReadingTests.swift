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

    @Test func `this process's start and parent are read`() {
        guard case let .read(start) = ProcessReader.start(of: getpid()) else {
            Issue.record("proc_pidinfo did not read this process")
            return
        }
        #expect(start.parent == getppid())
        #expect(start.seconds > 1_600_000_000)
    }

    @Test func `a pid that names no process is an error`() {
        #expect(ProcessReader.start(of: 999_999_999) == .failed(errno: ESRCH))
        #expect(ProcessReader.pathBucket(of: 999_999_999) == .failed(errno: ESRCH))
    }

    @Test func `this process's path is put in a bucket`() {
        guard case .classified = ProcessReader.pathBucket(of: getpid()) else {
            Issue.record("proc_pidpath did not read this process")
            return
        }
    }
}
