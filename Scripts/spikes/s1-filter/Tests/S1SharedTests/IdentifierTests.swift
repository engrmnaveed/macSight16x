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

    @Test func `a pid now held by its own process with a new parent is identified`() {
        var identifier = Identifier(capacity: 4)
        let reader = FakeReader()
        reader.starts[7] = .read(ProcessStart(seconds: 50, microseconds: 1, parent: 99))
        reader.paths[7] = .bucket(.curl)
        let bucket = identifier.bucket(
            of: TokenFacts(pid: 7, pidVersion: 2), expectedStart: Self.start, reader: reader
        )
        #expect(bucket == .curl)
        #expect(identifier.stats.replacedBeforeIdentified == 0)
    }
}

/// The background pass: what the flow-time identifier gave is not read again; every flow's parent, distinct processes
/// and path shapes are counted in its bucket.
struct BackgroundPassTests {
    private static let start = ProcessStart(seconds: 10, microseconds: 20, parent: 1)

    private static func record(
        app: TokenFacts?,
        process: TokenFacts? = nil,
        start: ProcessStart? = start,
        appClass: PathClass? = nil,
        processClass: PathClass? = nil
    ) -> FlowRecord {
        var record = FlowRecord.blank
        record.app = app
        record.process = process ?? app
        record.start = start
        record.appClass = appClass
        record.processClass = processClass
        return record
    }

    private static func pass(_ records: [FlowRecord], reader: FakeReader) -> IdentificationState {
        var identification = IdentificationState(batchCapacity: 16, cacheCapacity: 8)
        for record in records {
            _ = identification.spare.add(record)
        }
        identification.identifySpare(reader: reader)
        return identification
    }

    @Test func `a process the flow-time identifier gave a class is not read again`() {
        let reader = FakeReader()
        let app = TokenFacts(pid: 100, pidVersion: 1)
        let process = TokenFacts(pid: 200, pidVersion: 1)
        let identification = Self.pass(
            [Self.record(
                app: app, process: process, start: nil,
                appClass: PathClass(bucket: .safari), processClass: PathClass(bucket: .webKit)
            )],
            reader: reader
        )
        #expect(reader.pathCalls == 0)
        #expect(reader.startCalls == 0)
        let safari = identification.buckets[PathBucket.safari.index]
        #expect(safari.flows == 1)
        #expect(safari.bucketAtFlowTime == 1)
        #expect(safari.viaProcessBucket[PathBucket.webKit.index] == 1)
        #expect(safari.parentUnknown == 1)
    }

    @Test func `a parent is read once and put in a bucket, and one younger than the child is replaced`() {
        let reader = FakeReader()
        reader.starts[1] = .read(ProcessStart(seconds: 5, microseconds: 0, parent: 0))
        reader.paths[1] = .bucket(.otherApple)
        reader.starts[2] = .read(ProcessStart(seconds: 10, microseconds: 21, parent: 1))
        let found = PathClass(bucket: .curl)
        let child = Self.start
        let orphan = ProcessStart(seconds: 10, microseconds: 20, parent: 2)
        let identification = Self.pass(
            [
                Self.record(app: TokenFacts(pid: 100, pidVersion: 1), start: child, appClass: found),
                Self.record(app: TokenFacts(pid: 101, pidVersion: 1), start: child, appClass: found),
                Self.record(app: TokenFacts(pid: 102, pidVersion: 1), start: orphan, appClass: found),
                Self.record(app: TokenFacts(pid: 103, pidVersion: 1), start: nil, appClass: found),
            ],
            reader: reader
        )
        let curl = identification.buckets[PathBucket.curl.index]
        #expect(curl.parentBucket[PathBucket.otherApple.index] == 2)
        #expect(curl.parentReplaced == 1)
        #expect(curl.parentBucket[PathBucket.notIdentified.index] == 1)
        #expect(curl.parentUnknown == 1)
        #expect(reader.pathPids == [1])
        #expect(identification.identifier.stats.parentCacheHits == 1)
        #expect(identification.identifier.stats.parentPathRead == 1)
    }

    @Test func `distinct processes are counted once per bucket until a reset`() {
        let reader = FakeReader()
        let first = TokenFacts(pid: 100, pidVersion: 1)
        let second = TokenFacts(pid: 101, pidVersion: 1)
        let safari = PathClass(bucket: .safari)
        var identification = Self.pass(
            [
                Self.record(app: first, start: nil, appClass: safari),
                Self.record(app: first, start: nil, appClass: safari),
                Self.record(app: second, start: nil, appClass: safari),
                // The same process in another bucket counts there too.
                Self.record(app: first, start: nil, appClass: PathClass(bucket: .webKit)),
            ],
            reader: reader
        )
        #expect(identification.buckets[PathBucket.safari.index].flows == 3)
        #expect(identification.buckets[PathBucket.safari.index].distinctProcesses == 2)
        #expect(identification.buckets[PathBucket.webKit.index].distinctProcesses == 1)
        identification.resetCounters()
        _ = identification.spare.add(Self.record(app: first, start: nil, appClass: safari))
        identification.identifySpare(reader: reader)
        #expect(identification.buckets[PathBucket.safari.index].distinctProcesses == 1)
    }

    @Test func `when the set of counted processes is full, a new one is not counted, and that is counted`() {
        var identifier = Identifier(capacity: 2)
        let answers = [1, 2, 1, 3].map { pid in
            identifier.countsAsNew(TokenFacts(pid: Int32(pid), pidVersion: 1), in: .curl)
        }
        #expect(answers == [true, true, false, false])
        #expect(identifier.stats.distinctNotCounted == 1)
    }

    @Test func `the shapes of a path under /System/ are counted in the bucket it fell to`() {
        let reader = FakeReader()
        let catchAll = PathClass(
            bucket: .otherApple, shapes: PathShapes(underSystem: true, cryptexes: true, webKitProcessName: true)
        )
        reader.starts[100] = .read(Self.start)
        reader.paths[100] = .classified(catchAll)
        let identification = Self.pass(
            [
                Self.record(app: TokenFacts(pid: 100, pidVersion: 1)),
                Self.record(app: TokenFacts(pid: 101, pidVersion: 1), start: nil, appClass: catchAll),
                Self.record(app: TokenFacts(pid: 102, pidVersion: 1), start: nil, appClass: PathClass(bucket: .curl)),
            ],
            reader: reader
        )
        let otherApple = identification.buckets[PathBucket.otherApple.index]
        #expect(otherApple.flows == 2)
        #expect(otherApple.systemPath == 2)
        #expect(otherApple.systemPathWithCryptexes == 2)
        #expect(otherApple.systemPathWithWebKitProcessName == 2)
        #expect(otherApple.systemPathWithWebKitFramework == 0)
        #expect(otherApple.bucketAtFlowTime == 1)
        #expect(identification.buckets[PathBucket.curl.index].systemPath == 0)
    }
}
