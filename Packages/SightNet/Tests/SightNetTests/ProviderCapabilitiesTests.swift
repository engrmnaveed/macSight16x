// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

struct ProviderCapabilitiesTests {
    let sampling = ProviderCapabilities.sampling
    let filter = ProviderCapabilities.contentFilter(watchOnly: true)

    // MARK: - Coverage is a whole table

    @Test func `every fact has a coverage, read by name or by fact`() {
        let coverage = ConnectionCoverage(
            existence: .sampled,
            process: .exact,
            remoteAddress: .exact,
            hostName: .unavailable,
            bytes: .unavailable,
            startAndEnd: .sampled,
            direction: .inferred
        )
        let byFact = ConnectionFact.allCases.map { coverage[$0] }
        #expect(byFact == [.sampled, .exact, .exact, .unavailable, .unavailable, .sampled, .inferred])
        #expect(ConnectionFact.allCases.map(\.rawValue) == [
            "existence", "process", "remoteAddress", "hostName", "bytes", "startAndEnd", "direction",
        ])
    }

    @Test(arguments: ConnectionFact.allCases)
    func `a table with a fact left out does not decode`(fact: ConnectionFact) throws {
        var object = try Coding.object(ProviderCapabilities.sampling)
        var coverage = try #require(object["coverage"] as? [String: Any])
        #expect(coverage.removeValue(forKey: fact.rawValue) != nil)
        object["coverage"] = coverage
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProviderCapabilities.self, from: object)
        }
    }

    @Test(arguments: [
        "provider", "scope", "unreadableProcesses", "connectionsOverLimit", "coverage", "nameSources", "latestLook",
        "canEnforce", "needsFromPerson",
    ])
    func `capabilities with a field left out do not decode`(field: String) throws {
        var object = try Coding.object(ProviderCapabilities.contentFilter(watchOnly: false))
        #expect(object.removeValue(forKey: field) != nil)
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProviderCapabilities.self, from: object)
        }
    }

    @Test func `the small enumerations have stable names`() {
        #expect(ProcessScope.allCases.map(\.rawValue) == ["sameUser", "allProcesses"])
        #expect(ProviderRequirement.allCases.map(\.rawValue) == ["approveSystemExtension", "allowNetworkFilter"])
    }

    // MARK: - Records are checked against the table

    @Test func `records shaped like their provider's table contradict nothing`() {
        #expect(sampling.contradictions(in: Sample.sampled).isEmpty)
        #expect(filter.contradictions(in: Sample.filtered).isEmpty)
        #expect(filter.contradictions(in: Sample.unattributed).isEmpty)
        #expect(ProviderCapabilities.demo.contradictions(in: Sample.filtered).isEmpty)
    }

    @Test func `a zero from a provider that has no sizes is a contradiction`() {
        var connection = Sample.sampled
        connection.bytes = .known(ByteCounts(sent: 0, received: 0))
        #expect(sampling.contradictions(in: connection) == [.bytes])
    }

    @Test func `a name from a provider that has no names is a contradiction`() {
        var connection = Sample.sampled
        connection.hostName = .known(ObservedHostName(name: ObservedString(Sample.hostText), source: .flow))
        #expect(sampling.contradictions(in: connection) == [.hostName])
    }

    @Test func `a name from a source the provider does not have is a contradiction`() {
        var flowNamesOnly = filter
        flowNamesOnly.nameSources = [.flow]
        var connection = Sample.filtered
        connection.hostName = .known(ObservedHostName(name: ObservedString(Sample.hostText), source: .dnsAnswer))
        #expect(flowNamesOnly.contradictions(in: connection) == [.hostName])
        #expect(filter.contradictions(in: connection).isEmpty)
    }

    @Test func `the reason a fact is unknown has to agree with the table`() {
        var sampled = Sample.sampled
        sampled.bytes = .unknown(.notReported)
        #expect(sampling.contradictions(in: sampled) == [.bytes])

        var filtered = Sample.filtered
        filtered.hostName = .unknown(.notCovered)
        filtered.process = .unknown(.notCovered)
        #expect(filter.contradictions(in: filtered) == [.hostName, .process])
    }

    @Test func `a start or an end called exact by a provider that samples is a contradiction`() {
        var started = Sample.sampled
        started.firstSeenIsStart = true
        #expect(sampling.contradictions(in: started) == [.startAndEnd])

        var ended = Sample.sampled
        ended.end = ConnectionEnd(time: Sample.seen.addingTimeInterval(10), isExact: true)
        #expect(sampling.contradictions(in: ended) == [.startAndEnd])

        ended.end = ConnectionEnd(time: Sample.seen.addingTimeInterval(10), isExact: false)
        #expect(sampling.contradictions(in: ended).isEmpty)
    }

    @Test func `every contradiction in a record is listed`() {
        var connection = Sample.filtered
        connection.source = .sampling
        #expect(sampling.contradictions(in: connection) == [.hostName, .bytes, .startAndEnd])
    }

    // MARK: - Processes that could not be read

    @Test func `a running provider says how many processes in its scope it could not read, and how many it left out`(
    ) throws {
        var running = ProviderCapabilities.sampling
        running.unreadableProcesses = .known(2)
        running.connectionsOverLimit = .known(0)
        #expect(running != .sampling)
        #expect(running.scope == .sameUser)
        #expect(try Coding.throughJSON(running) == running)
        #expect(try Coding.throughPropertyList(running) == running)
        let object = try Coding.object(running)
        #expect((object["unreadableProcesses"] as? [String: Any])?["known"] as? Int == 2)
        #expect((object["connectionsOverLimit"] as? [String: Any])?["known"] as? Int == 0)
    }

    @Test func `before its first look a provider has no count, and says so instead of zero`() throws {
        let sampling = ProviderCapabilities.sampling
        #expect(sampling.unreadableProcesses == .unknown(.notReported))
        #expect(sampling.connectionsOverLimit == .unknown(.notReported))
        let object = try Coding.object(sampling)
        #expect((object["unreadableProcesses"] as? [String: Any])?["unknown"] as? String == "notReported")
    }

    @Test(arguments: ["unreadableProcesses", "connectionsOverLimit"])
    func `a count below zero, or with no reason for being unknown, does not decode`(field: String) throws {
        var object = try Coding.object(ProviderCapabilities.sampling)
        object[field] = ["known": -1]
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProviderCapabilities.self, from: object)
        }
        object[field] = 0
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProviderCapabilities.self, from: object)
        }
    }

    // MARK: - The latest look

    @Test func `the latest look is not known before the first, and not covered by a provider with exact times`() {
        #expect(ProviderCapabilities.sampling.latestLook == .unknown(.notReported))
        #expect(ProviderCapabilities.contentFilter(watchOnly: true).latestLook == .unknown(.notCovered))
        #expect(ProviderCapabilities.contentFilter(watchOnly: false).latestLook == .unknown(.notCovered))
        #expect(ProviderCapabilities.demo.latestLook == .unknown(.notCovered))
    }

    @Test func `a provider has a latest look to report exactly when it looks at intervals`() {
        for planned in PlannedCapabilitiesTests.planned {
            #expect((planned.interval == nil) == (planned.latestLook == .unknown(.notCovered)), "\(planned.provider)")
        }
    }

    @Test func `a running provider's latest look survives coding as a moment, never as a bare number`() throws {
        var running = ProviderCapabilities.sampling
        running.latestLook = .known(Sample.seen)
        #expect(try Coding.throughJSON(running) == running)
        #expect(try Coding.throughPropertyList(running) == running)
        var object = try Coding.object(running)
        #expect((object["latestLook"] as? [String: Any])?.keys.sorted() == ["known"])
        object["latestLook"] = Sample.seen.timeIntervalSinceReferenceDate
        #expect(throws: DecodingError.self) {
            try Coding.decode(ProviderCapabilities.self, from: object)
        }
    }

    @Test func `a count of processes not read leaves every record as honest as before`() {
        var running = ProviderCapabilities.sampling
        running.unreadableProcesses = .known(3)
        #expect(running.contradictions(in: Sample.sampled).isEmpty)
        #expect(running.contradictions(in: Sample.sampledEnded).isEmpty)
    }

    // MARK: - Attention

    @Test func `attention is the one SightCore has, under the name code that imports SightNet uses`() {
        #expect(SightNet.Attention.self == SightCore.Attention.self)
        let attention: SightNet.Attention = .background
        #expect(attention == SightCore.Attention(isWatched: false, focus: []))
    }
}
