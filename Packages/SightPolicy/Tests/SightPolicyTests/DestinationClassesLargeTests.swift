// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The largest knowledge base files the reader accepts, and what they cost the table (M3-22 part a): a pause is always
/// carried, so a file the reader accepts must never make a compile refuse, and the reader's limit on what a file costs
/// the string pool leaves room for the stated large policy and for what each actor has already reached.
@Suite("Destination classes: the largest files")
struct DestinationClassesLargeTests {
    /// What the pool must keep free for history beside the knowledge base and the stated large policy: 128 KiB.
    static let historyRoom = 128 * 1024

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

    static func knowledgeBase(_ bytes: [UInt8]) throws(DestinationRefusal) -> DestinationKnowledgeBase {
        try DestinationKnowledgeBase(decoding: bytes, suffixes: TableFixture.suffixes)
    }

    static func compiler(
        _ bytes: [UInt8],
        registry: AgentRegistry = TableFixture.registry
    ) throws -> PolicyCompiler {
        try PolicyCompiler(
            registry: registry,
            registryIdentity: TableFixture.registryIdentity,
            knowledgeBase: knowledgeBase(bytes),
            knowledgeBaseDigest: KnowledgeBaseFixture.digest
        )
    }

    @Test(arguments: KnowledgeBaseLimitFile.worst.map(\.name))
    func `the largest file of a worst shape is read, and costs the pool what the reader counts`(_ name: String) throws {
        let shape = try #require(KnowledgeBaseLimitFile.worst.first { $0.name == name })
        let file = KnowledgeBaseLimitFile(shape)
        #expect(file.bytes.count <= DestinationLimits.fileBytes)
        let knowledge = try Self.knowledgeBase(file.bytes)
        #expect(knowledge.tablePoolBytes == file.poolBytes)
        #expect(knowledge.tablePoolBytes <= DestinationLimits.tablePoolBytes)
        // It is the largest: the pool or the file is full to within the longest name that could still be added.
        let poolFull = DestinationLimits.tablePoolBytes - file.poolBytes < shape.services * (shape.own + shape.shared)
        let fileFull = DestinationLimits.fileBytes - file.bytes.count < shape.services * (shape.own + shape.shared)
        #expect(poolFull || fileFull || file.nameBytes == HostName.maximumBytes, "\(name)")
        // What it adds to the pool is what the reader counted: nothing else is in the table.
        let table = try Self.compiler(file.bytes, registry: TableFixture.emptyRegistry).compile(CompileCase.policy())
        #expect(table.count(.strings) == knowledge.tablePoolBytes)
    }

    @Test(arguments: KnowledgeBaseLimitFile.worst.map(\.name))
    func `with the stated large policy a worst file compiles, carries every pause and leaves 128 KiB of the pool`(
        _ name: String
    ) throws {
        let shape = try #require(KnowledgeBaseLimitFile.worst.first { $0.name == name })
        let file = KnowledgeBaseLimitFile(shape)
        let compiler = try Self.compiler(file.bytes)
        let large = TableCostTests.Large()
        // The policy and the knowledge base alone: what history takes is what the pool has left.
        let without = try compiler.compile(large.policy)
        #expect(without.count(.strings) + Self.historyRoom <= TableSection.strings.maximumCount, "\(name)")
        #expect(without.paused.count == 4)
        // And with the sessions and history of the stated large policy, nothing is refused and every pause is there.
        let table = try compiler.compile(large.policy, sessions: large.sessions, history: large.history)
        #expect(table.paused.count == large.policy.paused.actors.count)
        #expect(table.count(.strings) <= TableSection.strings.maximumCount)
        #expect(table.encodedByteCount <= TableLimits.totalBytes)
        print(
            "M3-22 worst shape: \(name); names of \(file.nameBytes) bytes; file \(file.bytes.count) bytes;",
            "knowledge base \(file.poolBytes) bytes of pool; with the large policy \(without.count(.strings)) bytes;",
            "left for history \(TableSection.strings.maximumCount - without.count(.strings)) bytes"
        )
    }

    @Test func `a file one byte over the limit is refused by the reader and never reaches the compiler`() throws {
        let atLimit = KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.mostShortest)
        #expect(atLimit.poolBytes == DestinationLimits.tablePoolBytes)
        _ = try Self.knowledgeBase(atLimit.bytes)
        let over = KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.mostShortest, over: 1)
        #expect(over.poolBytes == DestinationLimits.tablePoolBytes + 1)
        #expect(over.bytes.count <= DestinationLimits.fileBytes)
        #expect(throws: DestinationRefusal.tooCostlyForTable) { try Self.knowledgeBase(over.bytes) }
        // There is no knowledge base to give the compiler or the adapter, so no table is made from the file.
        #expect(throws: DestinationRefusal.tooCostlyForTable) { try Self.compiler(over.bytes) }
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

    @Test func `the largest file of 2,048 services of 8 domains is read, and its cost is stated`() throws {
        let file = KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.regular)
        let knowledge = try Self.knowledgeBase(file.bytes)
        #expect(knowledge.services.count == DestinationLimits.services)
        #expect(knowledge.tablePoolBytes <= DestinationLimits.tablePoolBytes)
        print(
            "M3-22 regular file: 2,048 services of 8 domains; the longest names \(file.nameBytes) bytes;",
            "file \(file.bytes.count) bytes; pool \(file.poolBytes) bytes"
        )
        // The fixture's own full file, with names of 22 to 25 bytes, is read: its keys cost 27,562, its 16,384 domains
        // 433,488 and its seven categories 106, which leaves 30,364 of the limit.
        let usual = try Self.knowledgeBase(Self.fullFile())
        #expect(usual.tablePoolBytes == 461_156)
        #expect(DestinationLimits.tablePoolBytes - usual.tablePoolBytes == 30364)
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
            "compile with the large policy \(compiling); table \(compiled.encodedByteCount) bytes;",
            "pool \(compiled.count(.strings)) bytes; classes \(compiled.count(.classes))"
        )
    }
}
