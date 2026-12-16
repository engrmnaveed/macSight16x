// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// The background identifier's cache stays within its size, and gives only what the reader confirmed.
struct IdentifierTests {
    @Test func `the cache never holds more than its capacity, and counts what it lets go`() {
        var identifier = Identifier(capacity: 4)
        for pid in Int32(1) ... 10 {
            identifier.learn(TokenFacts(pid: pid, pidVersion: 0), PathClass(bucket: .curl))
        }
        #expect(identifier.cached == 4)
        #expect(identifier.stats.cacheEvictions == 6)
        #expect(identifier.knows(TokenFacts(pid: 10, pidVersion: 0)))
        #expect(!identifier.knows(TokenFacts(pid: 1, pidVersion: 0)))
    }

    @Test func `a process the reader confirmed is found, and any other is not identified, with nothing read`() {
        var identifier = Identifier(capacity: 4)
        let known = TokenFacts(pid: 7, pidVersion: 2)
        identifier.learn(known, PathClass(bucket: .curl))
        identifier.learn(known, PathClass(bucket: .git))
        #expect(identifier.pathClass(of: known) == PathClass(bucket: .curl))
        #expect(identifier.pathClass(of: TokenFacts(pid: 7, pidVersion: 3)) == PathClass(bucket: .notIdentified))
        #expect(identifier.stats.cacheHits == 1)
        #expect(identifier.stats.cacheMisses == 1)
        #expect(identifier.cached == 1)
    }
}

/// The background pass: what the flow-time identifier gave is taken as it is, the rest from the reader's answers;
/// distinct processes and path shapes are counted in each bucket.
struct BackgroundPassTests {
    private static func record(
        app: TokenFacts?,
        process: TokenFacts? = nil,
        appClass: PathClass? = nil,
        processClass: PathClass? = nil
    ) -> FlowRecord {
        var record = FlowRecord.blank
        record.app = app
        record.process = process ?? app
        record.appClass = appClass
        record.processClass = processClass
        return record
    }

    private static func pass(
        _ records: [FlowRecord],
        answers: [(TokenFacts, PathClass)] = []
    ) -> IdentificationState {
        var identification = IdentificationState(batchCapacity: 16, cacheCapacity: 8)
        for (process, found) in answers {
            identification.learnForTest(process, found)
        }
        for record in records {
            _ = identification.spare.add(record)
        }
        identification.identifySpare()
        return identification
    }

    @Test func `the classes the flow-time identifier gave are taken as they are`() {
        let app = TokenFacts(pid: 100, pidVersion: 1)
        let process = TokenFacts(pid: 200, pidVersion: 1)
        let identification = Self.pass([Self.record(
            app: app, process: process, appClass: PathClass(bucket: .safari), processClass: PathClass(bucket: .webKit)
        )])
        let safari = identification.buckets[PathBucket.safari.index]
        #expect(safari.flows == 1)
        #expect(safari.bucketAtFlowTime == 1)
        #expect(safari.viaProcessBucket[PathBucket.webKit.index] == 1)
        #expect(identification.identifier.stats.cacheHits + identification.identifier.stats.cacheMisses == 0)
    }

    @Test func `the rest come from the reader's answers, and a process it had none for is not identified`() {
        let app = TokenFacts(pid: 100, pidVersion: 1)
        let process = TokenFacts(pid: 200, pidVersion: 1)
        let unknown = TokenFacts(pid: 300, pidVersion: 1)
        let identification = Self.pass(
            [
                Self.record(app: app, process: process),
                Self.record(app: unknown, process: process),
                Self.record(app: nil, process: unknown),
            ],
            answers: [(app, PathClass(bucket: .safari)), (process, PathClass(bucket: .webKit))]
        )
        let buckets = identification.buckets
        #expect(buckets[PathBucket.safari.index].flows == 1)
        #expect(buckets[PathBucket.safari.index].bucketAtFlowTime == 0)
        #expect(buckets[PathBucket.safari.index].viaProcessBucket[PathBucket.webKit.index] == 1)
        #expect(buckets[PathBucket.notIdentified.index].flows == 2)
        #expect(buckets[PathBucket.notIdentified.index].viaProcessBucket[PathBucket.webKit.index] == 1)
        #expect(identification.identifier.stats.cacheHits == 3)
        #expect(identification.identifier.stats.cacheMisses == 2)
    }

    @Test func `distinct processes are counted once per bucket until a reset`() {
        let first = TokenFacts(pid: 100, pidVersion: 1)
        let second = TokenFacts(pid: 101, pidVersion: 1)
        let safari = PathClass(bucket: .safari)
        var identification = Self.pass(
            [
                Self.record(app: first, appClass: safari),
                Self.record(app: first, appClass: safari),
                Self.record(app: second, appClass: safari),
                // The same process in another bucket counts there too.
                Self.record(app: first, appClass: PathClass(bucket: .webKit)),
            ]
        )
        #expect(identification.buckets[PathBucket.safari.index].flows == 3)
        #expect(identification.buckets[PathBucket.safari.index].distinctProcesses == 2)
        #expect(identification.buckets[PathBucket.webKit.index].distinctProcesses == 1)
        identification.resetCounters()
        _ = identification.spare.add(Self.record(app: first, appClass: safari))
        identification.identifySpare()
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
        let catchAll = PathClass(
            bucket: .otherApple, shapes: PathShapes(underSystem: true, cryptexes: true, webKitProcessName: true)
        )
        let identification = Self.pass(
            [
                Self.record(app: TokenFacts(pid: 100, pidVersion: 1)),
                Self.record(app: TokenFacts(pid: 101, pidVersion: 1), appClass: catchAll),
                Self.record(app: TokenFacts(pid: 102, pidVersion: 1), appClass: PathClass(bucket: .curl)),
            ],
            answers: [(TokenFacts(pid: 100, pidVersion: 1), catchAll)]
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
