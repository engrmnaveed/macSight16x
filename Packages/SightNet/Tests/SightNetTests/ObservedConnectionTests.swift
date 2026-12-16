// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

struct ObservedConnectionTests {
    @Test(arguments: [Sample.sampled, Sample.filtered, Sample.unattributed])
    func `a connection survives coding unchanged`(connection: ObservedConnection) throws {
        #expect(try Coding.throughJSON(connection) == connection)
        #expect(try Coding.throughPropertyList(connection) == connection)
    }

    @Test func `the largest sizes survive coding`() throws {
        var connection = Sample.filtered
        connection.bytes = .known(ByteCounts(sent: .max, received: .max))
        #expect(try Coding.throughJSON(connection) == connection)
        #expect(try Coding.throughPropertyList(connection) == connection)
    }

    // MARK: - A fact the provider does not have cannot be read as a value

    @Test func `a sampled connection has no size and no name to read`() {
        let connection = Sample.sampled
        #expect(connection.bytes == .unknown(.notCovered))
        #expect(connection.hostName == .unknown(.notCovered))
        #expect(connection.bytes != .known(ByteCounts(sent: 0, received: 0)))
        if case .known = connection.bytes {
            Issue.record("a size was read from a provider that has none")
        }
        if case .known = connection.hostName {
            Issue.record("a name was read from a provider that has none")
        }
    }

    @Test func `an unknown size is coded as a reason, with no number in it`() throws {
        let object = try Coding.object(Sample.sampled)
        let bytes = try #require(object["bytes"] as? [String: Any])
        #expect(Set(bytes.keys) == ["unknown"])
        #expect(bytes["unknown"] as? String == "notCovered")
        let hostName = try #require(object["hostName"] as? [String: Any])
        #expect(Set(hostName.keys) == ["unknown"])
    }

    @Test(arguments: ["process", "local", "remote", "direction", "hostName", "bytes", "firstSeenIsStart", "sighted"])
    func `a record with a fact left out does not decode`(field: String) throws {
        for record in [Sample.filtered, Sample.sampled] {
            var object = try Coding.object(record)
            #expect(object.removeValue(forKey: field) != nil)
            #expect(throws: DecodingError.self) {
                try Coding.decode(ObservedConnection.self, from: object)
            }
        }
    }

    // MARK: - Whether a sampled connection is still sighted

    @Test(arguments: [true, false, nil] as [Bool?])
    func `whether a connection is sighted survives coding, none included`(sighted: Bool?) throws {
        var connection = Sample.sampled
        connection.sighted = sighted
        #expect(try Coding.throughJSON(connection) == connection)
        #expect(try Coding.throughPropertyList(connection) == connection)
    }

    @Test func `a provider with exact times codes no sighting as a key that is null, never a missing one`() throws {
        let object = try Coding.object(Sample.filtered)
        #expect(object["sighted"] is NSNull)
        #expect(try Coding.decode(ObservedConnection.self, from: object).sighted == nil)
        let sampled = try Coding.object(Sample.sampled)
        #expect(sampled["sighted"] as? Bool == true)
    }

    @Test func `a sighting that is not a boolean does not decode`() throws {
        var object = try Coding.object(Sample.sampled)
        for wrong: Any in ["true", 1, ["known": true]] {
            object["sighted"] = wrong
            #expect(throws: DecodingError.self) {
                try Coding.decode(ObservedConnection.self, from: object)
            }
        }
    }

    @Test func `the initializer leaves a sighting out for a provider with exact times`() {
        let flow = ObservedConnection(
            id: Sample.filtered.id,
            source: .contentFilter,
            process: Sample.filtered.process,
            transport: .udp,
            local: Sample.filtered.local,
            remote: Sample.filtered.remote,
            direction: Sample.filtered.direction,
            hostName: Sample.filtered.hostName,
            bytes: Sample.filtered.bytes,
            firstSeen: Sample.filtered.firstSeen,
            firstSeenIsStart: true,
            lastSeen: Sample.filtered.lastSeen,
            end: Sample.filtered.end
        )
        #expect(flow == Sample.filtered)
        #expect(flow.sighted == nil)
    }

    @Test func `a bare zero in place of a size does not decode`() throws {
        var object = try Coding.object(Sample.sampled)
        object["bytes"] = 0
        #expect(throws: DecodingError.self) {
            try Coding.decode(ObservedConnection.self, from: object)
        }
        object["bytes"] = ["sent": 0, "received": 0]
        #expect(throws: DecodingError.self) {
            try Coding.decode(ObservedConnection.self, from: object)
        }
    }

    @Test func `an unattributed connection has no process to read, and says the system gave none`() {
        #expect(Sample.unattributed.process == .unknown(.notReported))
        #expect(Sample.unattributed.remote == .unknown(.notReported))
    }

    // MARK: - First seen is not started

    @Test func `a sampled connection has sightings, and its first sighting is not its start`() {
        let connection = Sample.sampled
        #expect(connection.firstSeen == Sample.seen)
        #expect(connection.lastSeen == Sample.seen.addingTimeInterval(5))
        #expect(!connection.firstSeenIsStart)
        #expect(connection.end == nil)
    }

    @Test func `an open connection has no end, and codes without one`() throws {
        let object = try Coding.object(Sample.sampled)
        #expect(object["end"] == nil)
        #expect(try Coding.decode(ObservedConnection.self, from: object).end == nil)
    }

    @Test func `an end says whether its time is the moment the connection closed`() throws {
        let exact = ConnectionEnd(time: Sample.seen, isExact: true)
        let noticed = ConnectionEnd(time: Sample.seen, isExact: false)
        #expect(exact != noticed)
        #expect(try Coding.throughJSON(noticed) == noticed)
        #expect(try Coding.throughPropertyList(exact) == exact)
    }

    // MARK: - Observed text

    @Test func `a host name carries the source it came from`() throws {
        let name = ObservedHostName(name: ObservedString(Sample.hostText), source: .tlsClientHello)
        #expect(name.name.untrusted == Sample.hostText)
        #expect(name.source == .tlsClientHello)
        #expect(name != ObservedHostName(name: ObservedString(Sample.hostText), source: .flow))
        #expect(try Coding.throughJSON(name) == name)
        #expect(NameSource.allCases.map(\.rawValue) == ["flow", "dnsAnswer", "tlsClientHello"])
    }

    @Test func `printing a connection never shows its host name`() {
        var dumped = ""
        dump(Sample.filtered, to: &dumped)
        let printed = ["\(Sample.filtered)", String(reflecting: Sample.filtered), dumped]
        for output in printed {
            #expect(!output.contains(Sample.hostText))
        }
    }

    // MARK: - Small types

    @Test func `a connection identifier is coded as a bare identifier`() throws {
        let data = try JSONEncoder().encode([Sample.sampled.id])
        #expect(String(data: data, encoding: .utf8) == "[\"00000000-0000-4000-8000-000000000001\"]")
        #expect(try Coding.throughPropertyList(Sample.sampled.id) == Sample.sampled.id)
    }

    @Test func `a connection identifier decodes from a bare identifier, and from nothing else`() throws {
        let decoded = try Coding.decode([ConnectionID].self, fromJSON: "[\"00000000-0000-4000-8000-000000000001\"]")
        #expect(decoded == [Sample.sampled.id])
        #expect(throws: DecodingError.self) {
            try Coding.decode(
                [ConnectionID].self,
                fromJSON: "[{\"rawValue\":\"00000000-0000-4000-8000-000000000001\"}]"
            )
        }
    }

    @Test func `a connection identifier is a typed identifier like the others`() {
        func isTyped(_: (some TypedIdentifier).Type) -> Bool {
            true
        }
        #expect(isTyped(ConnectionID.self))
        #expect(ConnectionID() != ConnectionID())
    }

    @Test func `the small enumerations have stable names`() {
        #expect(Transport.allCases.map(\.rawValue) == ["tcp", "udp", "other"])
        #expect(Direction.allCases.map(\.rawValue) == ["outbound", "inbound"])
        #expect(ConnectionProviderID.allCases.map(\.rawValue) == ["sampling", "contentFilter", "demo"])
    }
}
