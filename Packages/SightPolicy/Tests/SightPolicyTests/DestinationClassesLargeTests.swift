// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The largest knowledge base files the reader accepts, and what they cost the table (M3-22 part a, ruling Q12: a
/// pause is always carried, so a legal file must never make a compile refuse).
@Suite("Destination classes: the largest files")
struct DestinationClassesLargeTests {
    static func domain(_ service: Int, _ place: Int, length: Int) -> String {
        // Three labels of 63 bytes, 63 bytes, and a last label that makes the name `length` bytes (at most 253).
        let tail = String(repeating: "b", count: 63) + "." + String(repeating: "c", count: 63) + "."
        let unique = "d\(service)x\(place)"
        let first = unique + String(repeating: "a", count: 63 - unique.utf8.count)
        let last = max(1, length - first.utf8.count - tail.utf8.count - 1)
        return first + "." + tail + String(repeating: "e", count: last)
    }

    /// The file with the most pool bytes the reader's limits allow: services of 32 own and 8 shared domains of 253
    /// bytes
    /// each, as many as 1 MiB holds, the last one cut to fit.
    static func mostPool() -> [UInt8] {
        let categories = DestinationCategory.allCases
        func service(_ number: Int, own: Int, shared: Int) -> KnowledgeService {
            KnowledgeService(
                "service-\(number)",
                categories[number % categories.count],
                domains: (0 ..< own).map { domain(number, $0, length: 253) },
                shared: (0 ..< shared).map { domain(number, 100 + $0, length: 253) }
            )
        }
        var services: [KnowledgeService] = []
        while true {
            let next = service(services.count, own: DestinationLimits.domains, shared: DestinationLimits.sharedDomains)
            guard KnowledgeBaseFixture.file(services + [next]).count <= DestinationLimits.fileBytes else { break }
            services.append(next)
        }
        // The last service takes the own domains that still fit.
        var own = 1
        while own < DestinationLimits.domains,
              KnowledgeBaseFixture.file(services + [service(services.count, own: own + 1, shared: 0)]).count
              <= DestinationLimits.fileBytes
        {
            own += 1
        }
        services.append(service(services.count, own: own, shared: 0))
        return KnowledgeBaseFixture.file(services)
    }

    /// The full file in the plan's sense: 2,048 services of 8 domains each, the most the file may list, on names of the
    /// length a real service has.
    static func fullFile() -> [UInt8] {
        let categories = DestinationCategory.allCases
        return KnowledgeBaseFixture.file((0 ..< DestinationLimits.services).map { number in
            KnowledgeService(
                "service-\(number)",
                categories[number % categories.count],
                domains: (0 ..< 8).map { "api\($0).service-\(number).example" }
            )
        })
    }

    static func compiler(_ bytes: [UInt8]) throws -> PolicyCompiler {
        try PolicyCompiler(
            registry: TableFixture.registry,
            registryIdentity: TableFixture.registryIdentity,
            knowledgeBase: DestinationKnowledgeBase(decoding: bytes, suffixes: TableFixture.suffixes),
            knowledgeBaseDigest: KnowledgeBaseFixture.digest
        )
    }

    @Test func `the file with the most pool bytes is read, and its table fits the pool on its own`() throws {
        let bytes = Self.mostPool()
        #expect(bytes.count <= DestinationLimits.fileBytes && bytes.count > DestinationLimits.fileBytes - 4096)
        let knowledge = try DestinationKnowledgeBase(decoding: bytes, suffixes: TableFixture.suffixes)
        #expect(knowledge.services.count > 100)
        let table = try Self.compiler(bytes).compile(CompileCase.policy())
        #expect(table.services.count == knowledge.services.count)
        #expect(table.count(.strings) <= TableSection.strings.maximumCount)
        #expect(table.count(.classes) == knowledge.services
            .reduce(0) { $0 + $1.domains.count + $1.sharedDomains.count })
    }

    @Test func `the full file of 2,048 services with the stated large policy compiles, every pause carried`() throws {
        let bytes = Self.fullFile()
        #expect(bytes.count <= DestinationLimits.fileBytes)
        let large = TableCostTests.Large()
        let table = try Self.compiler(bytes).compile(large.policy, sessions: large.sessions, history: large.history)
        #expect(table.services.count == DestinationLimits.services)
        #expect(table.count(.classes) == DestinationLimits.domainsInFile)
        #expect(table.count(.strings) <= TableSection.strings.maximumCount)
        #expect(table.encodedByteCount <= TableLimits.totalBytes)
        #expect(table.paused.count == large.policy.paused.actors.count)
        #expect(table.paused.count == 4)
    }

    /// Q12. The ruling: a pause is always carried, so the largest file the reader accepts, with the stated large
    /// policy, must compile. It does not: that file's names fill 98 per cent of the 1 MiB pool on their own, and the
    /// policy's strings do not fit beside them, so the compile is refused for the pool, and with it the pauses. This
    /// test holds that as a known issue until the choice is made (a limit in the reader on the names' bytes, or leaving
    /// classes out with a header flag, which is a new version). When it is fixed the issue stops, and this test fails
    /// until the marker is taken off.
    @Test func `the largest file with the stated large policy compiles, every pause carried`() throws {
        let compiler = try Self.compiler(Self.mostPool())
        let large = TableCostTests.Large()
        withKnownIssue("Q12: the largest legal file overflows the 1 MiB pool beside the stated large policy") {
            let table = try compiler.compile(large.policy, sessions: large.sessions, history: large.history)
            #expect(table.paused.count == 4)
        }
    }

    @Test func `the refusal for the largest file with the stated large policy is the pool`() throws {
        let compiler = try Self.compiler(Self.mostPool())
        let large = TableCostTests.Large()
        #expect(throws: CompileRefusal.tooManyRecords(.strings)) {
            try compiler.compile(large.policy, sessions: large.sessions, history: large.history)
        }
    }
}

/// Measures the adapter and the compile on the full file, as `TableCostTests` does; only when asked for:
///
///     SIGHT_MEASURE=policy swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightPolicy --filter DestinationClassesCostTests
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "policy"))
struct DestinationClassesCostTests {
    @Test func `the adapter and the compile on the full file`() throws {
        let bytes = DestinationClassesLargeTests.fullFile()
        let clock = ContinuousClock()
        var knowledge: DestinationKnowledgeBase?
        let reading = try clock.measure {
            knowledge = try DestinationKnowledgeBase(decoding: bytes, suffixes: TableFixture.suffixes)
        }
        let read = try #require(knowledge)
        var classes: DestinationClasses?
        let adapting = try clock.measure {
            classes = try DestinationClasses(knowledgeBase: read, digest: KnowledgeBaseFixture.digest)
        }
        let large = TableCostTests.Large()
        let compiler = try PolicyCompiler(
            registry: TableFixture.registry,
            registryIdentity: TableFixture.registryIdentity,
            classes: #require(classes),
            suffixes: read.suffixes
        )
        var table: DecisionTable?
        let compiling = try clock.measure {
            table = try compiler.compile(large.policy, sessions: large.sessions, history: large.history)
        }
        let compiled = try #require(table)
        print(
            "M3-22 measure: file \(bytes.count) bytes; read \(reading); adapter \(adapting);",
            "compile with the large policy \(compiling); table \(compiled.encodedByteCount) bytes; pool \(compiled.count(.strings)) bytes;",
            "classes \(compiled.count(.classes))"
        )
    }
}
