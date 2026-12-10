// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

struct ProcessCapabilitiesTests {
    /// One row of the table: what a provider knows about one fact, for the person's own processes and for
    /// everyone else's.
    struct Row: Sendable {
        let fact: ProcessFact
        let sameUser: Coverage
        let otherAccounts: Coverage
    }

    /// The sampling scanner, from spike S7 §4.9.
    static let samplingRows = [
        Row(fact: .existence, sameUser: .sampled, otherAccounts: .sampled),
        Row(fact: .startAndExit, sameUser: .sampled, otherAccounts: .sampled),
        Row(fact: .parent, sameUser: .exact, otherAccounts: .exact),
        Row(fact: .owner, sameUser: .exact, otherAccounts: .exact),
        Row(fact: .executable, sameUser: .exact, otherAccounts: .exact),
        Row(fact: .signingIdentity, sameUser: .exact, otherAccounts: .exact),
        Row(fact: .workingDirectory, sameUser: .exact, otherAccounts: .unavailable),
        Row(fact: .responsibleProcess, sameUser: .unavailable, otherAccounts: .unavailable),
    ]

    static let planned: [ProcessCapabilities] = [.sampling, .demo]

    @Test func `the table has a row for every fact`() {
        #expect(Self.samplingRows.map(\.fact) == ProcessFact.allCases)
        #expect(ProcessFact.allCases.map(\.rawValue) == [
            "existence", "startAndExit", "parent", "owner", "executable", "signingIdentity",
            "workingDirectory", "responsibleProcess",
        ])
    }

    @Test(arguments: samplingRows)
    func `the sampling scanner's coverage of a fact is as measured`(row: Row) {
        let sampling = ProcessCapabilities.sampling
        #expect(sampling.coverage(of: row.fact, ownedByPerson: true) == row.sameUser)
        #expect(sampling.coverage(of: row.fact, ownedByPerson: false) == row.otherAccounts)
        #expect(sampling.sameUser[row.fact] == row.sameUser)
        #expect(sampling.otherAccounts[row.fact] == row.otherAccounts)
    }

    @Test func `the sampling scanner looks at an interval`() {
        #expect(ProcessCapabilities.sampling.provider == .sampling)
        #expect(ProcessCapabilities.sampling.interval == .seconds(5))
    }

    @Test(arguments: ProcessFact.allCases)
    func `demo knows every fact about every process`(fact: ProcessFact) {
        #expect(ProcessCapabilities.demo.provider == .demo)
        #expect(ProcessCapabilities.demo.interval == nil)
        #expect(ProcessCapabilities.demo.coverage(of: fact, ownedByPerson: true) == .exact)
        #expect(ProcessCapabilities.demo.coverage(of: fact, ownedByPerson: false) == .exact)
    }

    @Test(arguments: ProcessProviderID.allCases)
    func `every provider has a planned table, under its own name`(provider: ProcessProviderID) {
        #expect(ProcessCapabilities.planned(for: provider).provider == provider)
        #expect(ProcessProviderID.allCases.map(\.rawValue) == ["sampling", "demo"])
    }

    @Test func `no planned table guesses how many processes it leaves out over the limit`() {
        #expect(ProcessCapabilities.sampling.processesOverLimit == .unknown(.notReported))
        #expect(ProcessCapabilities.demo.processesOverLimit == .known(0))
    }

    @Test func `a running provider says how many processes it left out, and a count below zero does not decode`(
    ) throws {
        var running = ProcessCapabilities.sampling
        running.processesOverLimit = .known(12)
        #expect(try Coding.throughJSON(running) == running)
        var object = try Coding.object(running)
        object["processesOverLimit"] = ["known": -1]
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProcessCapabilities.self, from: object)
        }
        object.removeValue(forKey: "processesOverLimit")
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProcessCapabilities.self, from: object)
        }
    }

    @Test(arguments: planned)
    func `a planned table survives coding unchanged`(table: ProcessCapabilities) throws {
        #expect(try Coding.throughJSON(table) == table)
        #expect(try Coding.throughPropertyList(table) == table)
    }

    @Test(arguments: ProcessFact.allCases)
    func `a table with a fact left out does not decode`(fact: ProcessFact) throws {
        var object = try Coding.object(ProcessCapabilities.sampling)
        var coverage = try #require(object["otherAccounts"] as? [String: Any])
        #expect(coverage.removeValue(forKey: fact.rawValue) != nil)
        object["otherAccounts"] = coverage
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProcessCapabilities.self, from: object)
        }
    }

    // MARK: - Records are checked against the table

    @Test func `records shaped like the scanner's table contradict nothing`() {
        let sampling = ProcessCapabilities.sampling
        #expect(sampling.contradictions(in: Sample.ownProcess, ownedByPerson: true).isEmpty)
        #expect(sampling.contradictions(in: Sample.systemProcess, ownedByPerson: false).isEmpty)
    }

    @Test func `a working directory for another account's process is a contradiction`() {
        var process = Sample.systemProcess
        process.workingDirectory = .known(ObservedString(""))
        let found = ProcessCapabilities.sampling.contradictions(in: process, ownedByPerson: false)
        #expect(found == [.workingDirectory])
    }

    @Test func `a responsible process from the scanner is a contradiction`() {
        var process = Sample.ownProcess
        process.responsible = .known(Sample.parent)
        let found = ProcessCapabilities.sampling.contradictions(in: process, ownedByPerson: true)
        #expect(found == [.responsibleProcess])
    }

    @Test func `the reason a fact is unknown has to agree with the table`() {
        var process = Sample.ownProcess
        process.workingDirectory = .unknown(.notCovered)
        process.name = .unknown(.notCovered)
        process.responsible = .unknown(.notReported)
        let found = ProcessCapabilities.sampling.contradictions(in: process, ownedByPerson: true)
        #expect(found == [.workingDirectory, .executable, .responsibleProcess])
    }

    @Test func `an exit called exact by a provider that samples is a contradiction`() {
        var process = Sample.ownProcess
        process.exit = ProcessExit(time: Sample.seen.addingTimeInterval(30), isExact: true)
        #expect(ProcessCapabilities.sampling.contradictions(in: process, ownedByPerson: true) == [.startAndExit])
        #expect(ProcessCapabilities.demo.contradictions(in: process, ownedByPerson: true) == [.responsibleProcess])
    }
}
