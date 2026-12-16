// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// Coding helpers shared by the tests. Records cross XPC and are stored, so each is tried as JSON and as a
/// binary property list.
enum Coding {
    static func throughJSON<Value: Codable>(_ value: Value) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value))
    }

    /// A property list cannot hold a bare value at the top, so the value travels inside an array.
    static func throughPropertyList<Value: Codable>(_ value: Value) throws -> Value {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let decoded = try PropertyListDecoder().decode([Value].self, from: encoder.encode([value]))
        return try #require(decoded.first)
    }

    /// The value as a JSON object, so a test can look at its shape or take a field out.
    static func object(_ value: some Encodable) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
        return try #require(object as? [String: Any])
    }

    static func decode<Value: Decodable>(_: Value.Type, from object: [String: Any]) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONSerialization.data(withJSONObject: object))
    }

    static func decode<Value: Decodable>(_: Value.Type, fromJSON text: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: Data(text.utf8))
    }
}

/// Records shaped like the ones each planned provider reports. Addresses are from the ranges reserved for
/// documentation, and nothing here was observed on a real machine.
enum Sample {
    static let seen = Date(timeIntervalSince1970: 1_796_000_000)
    static let process = ProcessKey(pid: 4242, startMicroseconds: 1_795_999_000_000_000)
    static let local = Endpoint(address: .ipv4(192, 0, 2, 7), port: 51000)
    static let remote = Endpoint(address: .ipv4(203, 0, 113, 10), port: 443)
    static let hostText = "api.example.com"

    /// As the sampling provider reports it: an address, no name, no sizes, sightings and not times, and seen by its
    /// latest look.
    static let sampled = ObservedConnection(
        id: ConnectionID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!),
        source: .sampling,
        process: .known(process),
        transport: .tcp,
        local: .known(local),
        remote: .known(remote),
        direction: .known(.outbound),
        hostName: .unknown(.notCovered),
        bytes: .unknown(.notCovered),
        firstSeen: seen,
        firstSeenIsStart: false,
        lastSeen: seen.addingTimeInterval(5),
        end: nil,
        sighted: true
    )

    /// As the content filter is planned to report it: every fact filled, and closed at a known moment.
    static let filtered = ObservedConnection(
        id: ConnectionID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!),
        source: .contentFilter,
        process: .known(process),
        transport: .udp,
        local: .known(local),
        remote: .known(Endpoint(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 0x10), port: 443)),
        direction: .known(.outbound),
        hostName: .known(ObservedHostName(name: ObservedString(hostText), source: .flow)),
        bytes: .known(ByteCounts(sent: 1200, received: 48000)),
        firstSeen: seen,
        firstSeenIsStart: true,
        lastSeen: seen.addingTimeInterval(12),
        end: ConnectionEnd(time: seen.addingTimeInterval(12), isExact: true)
    )

    /// The sampled connection as the sampling provider ends it: found gone at a later look, so the end is not
    /// the moment it closed.
    static let sampledEnded = ended(sampled, at: seen.addingTimeInterval(10), isExact: false)

    /// The filtered connection while it is still open, before its final counts.
    static let filteredOpen: ObservedConnection = {
        var connection = filtered
        connection.bytes = .known(ByteCounts(sent: 600, received: 16000))
        connection.lastSeen = seen.addingTimeInterval(6)
        connection.end = nil
        return connection
    }()

    /// A filter flow the system gave no process, endpoint or name for. It is still a connection.
    static let unattributed = ObservedConnection(
        id: ConnectionID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000003")!),
        source: .contentFilter,
        process: .unknown(.notReported),
        transport: .other,
        local: .unknown(.notReported),
        remote: .unknown(.notReported),
        direction: .known(.inbound),
        hostName: .unknown(.notReported),
        bytes: .unknown(.notReported),
        firstSeen: seen,
        firstSeenIsStart: true,
        lastSeen: seen,
        end: nil
    )

    static let gap = ObservationGap(from: seen, to: seen.addingTimeInterval(90), reason: .fellBehind)!

    /// A connection's final record: `connection` with its end, last seen open at the end if the end is exact.
    static func ended(_ connection: ObservedConnection, at time: Date, isExact: Bool) -> ObservedConnection {
        var record = connection
        record.end = ConnectionEnd(time: time, isExact: isExact)
        if isExact {
            record.lastSeen = time
        }
        return record
    }
}
