// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared
import Testing

/// The background identifier's cache stays within its size, and a pid that changed hands is not identified.
struct IdentifierTests {
    private static let start = ProcessStart(seconds: 50, microseconds: 1, parent: 1)

    @Test func `the cache never holds more than its capacity, and counts what it lets go`() {
        var identifier = Identifier(capacity: 4)
        let reader = FakeReader()
        for pid in Int32(1) ... 10 {
            _ = identifier.bucket(of: TokenFacts(pid: pid, pidVersion: 0), expectedStart: nil, reader: reader)
        }
        #expect(identifier.cached == 4)
        #expect(identifier.stats.cacheEvictions == 6)
        #expect(identifier.stats.cacheMisses == 10)
    }

    @Test func `a cached process is not read again`() {
        var identifier = Identifier(capacity: 4)
        let reader = FakeReader()
        reader.paths[7] = .bucket(.curl)
        let token = TokenFacts(pid: 7, pidVersion: 2)
        #expect(identifier.bucket(of: token, expectedStart: nil, reader: reader) == .curl)
        #expect(identifier.bucket(of: token, expectedStart: nil, reader: reader) == .curl)
        #expect(reader.pathCalls == 1)
        #expect(identifier.stats.cacheHits == 1)
    }

    @Test func `a pid now held by a process that started at another time is not identified`() {
        var identifier = Identifier(capacity: 4)
        let reader = FakeReader()
        reader.starts[7] = .read(ProcessStart(seconds: 99, microseconds: 1, parent: 1))
        reader.paths[7] = .bucket(.curl)
        let bucket = identifier.bucket(
            of: TokenFacts(pid: 7, pidVersion: 2), expectedStart: Self.start, reader: reader
        )
        #expect(bucket == .notIdentified)
        #expect(identifier.stats.replacedBeforeIdentified == 1)
        #expect(reader.pathCalls == 0)
    }

    @Test func `path failures are counted by kind, and nothing failed is cached`() {
        var identifier = Identifier(capacity: 4)
        let reader = FakeReader()
        reader.paths[1] = .failed(errno: ESRCH)
        reader.paths[2] = .failed(errno: EPERM)
        reader.paths[3] = .failed(errno: EINVAL)
        for pid in Int32(1) ... 3 {
            let bucket = identifier.bucket(of: TokenFacts(pid: pid, pidVersion: 0), expectedStart: nil, reader: reader)
            #expect(bucket == .notIdentified)
        }
        #expect(identifier.stats.pathGone == 1)
        #expect(identifier.stats.pathDenied == 1)
        #expect(identifier.stats.pathOtherError == 1)
        #expect(identifier.stats.pathOtherLastErrno == Int64(EINVAL))
        #expect(identifier.cached == 0)
    }
}
