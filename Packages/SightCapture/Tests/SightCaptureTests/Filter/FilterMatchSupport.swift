// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// What a filter's text says of a record.
func answer(_ text: String, _ connection: FilterConnection) throws(FilterError) -> FilterAnswer {
    try FilterEvaluator(Filter(parsing: text, for: .connections)).answer(for: connection)
}

/// What a filter's text says of a packet.
func answer(_ text: String, _ packet: SamplePacket) throws(FilterError) -> FilterAnswer {
    try FilterEvaluator(Filter(parsing: text, for: .packets)).answer(for: packet)
}

/// Observed text that is only the first part of what was observed.
func cut(_ kept: String) -> ObservedString {
    struct Coded: Encodable {
        let text: String
        let truncated = true
    }
    // The coding is the one way to mark a short text as cut; a provider cuts at 4,096 bytes.
    let observed = try! JSONDecoder().decode(ObservedString.self, from: JSONEncoder().encode(Coded(text: kept)))
    precondition(observed.isTruncated)
    return observed
}

/// An actor's shown name and its registry identifier, if it has one.
func names(_ shown: String, _ identifier: String? = nil) -> FilterActorNames {
    FilterActorNames(shown: ObservedString(shown), identifier: identifier.map { ObservedString($0) })
}

/// A connection made up for tests: names are invented, and addresses come from the documentation ranges.
enum SampleConnection {
    static let start = Date(timeIntervalSince1970: 1_700_000_000)
    static let asOf = start.addingTimeInterval(90)

    /// A provider's record with every fact known: open, sighted by its events, 30 seconds old when last reported.
    static let observed = ObservedConnection(
        id: ConnectionID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!),
        source: .contentFilter,
        process: .known(ProcessKey(pid: 47102, startMicroseconds: 1)),
        transport: .tcp,
        local: .known(Endpoint(address: .ipv4(192, 0, 2, 10), port: 50123)),
        remote: .known(Endpoint(address: .ipv4(203, 0, 113, 7), port: 443)),
        direction: .known(.outbound),
        hostName: .known(ObservedHostName(name: ObservedString("API.example.com."), source: .flow)),
        bytes: .known(ByteCounts(sent: 1500, received: 2_000_000)),
        firstSeen: start,
        firstSeenIsStart: true,
        lastSeen: start.addingTimeInterval(30),
        end: nil
    )

    /// The coverage of a provider that is told of every connection.
    static let coverage = ProviderCapabilities.contentFilter(watchOnly: false).coverage

    /// What a row that may show all of a record's far end shows of it.
    static func destination(_ record: ObservedConnection) -> FilterDestination {
        .shown(
            hostName: record.hostName.map(\.name), address: record.remote.map(\.address),
            port: record.remote.map(\.port)
        )
    }

    /// What a filter reads of `observed` after a change, with everything the caller adds known. The row shows the far
    /// end whole unless another destination is given.
    static func facts(
        asOf moment: Date = asOf,
        coverage: ConnectionCoverage = coverage,
        destination: FilterDestination? = nil,
        _ change: (inout ObservedConnection) -> Void = { _ in }
    ) -> FilterConnection {
        var record = observed
        change(&record)
        return FilterConnection(
            record,
            coverage: coverage,
            destination: destination ?? Self.destination(record),
            actor: .known(names("Claude Code", "claude-code")),
            processName: .known(ObservedString("node")),
            session: .known(ObservedString("acme-api")),
            tls: .known(.tls13),
            verdict: .known(.inScope),
            rule: .known(ObservedString("Work scope")),
            asOf: moment
        )
    }

    /// `facts()` once the connection was seen to end, after 90 seconds, so that every fact is known and exact.
    static let ended = facts { $0.end = ConnectionEnd(time: asOf, isExact: true) }

    /// `facts()` with some of what a filter reads replaced.
    static func with(_ change: (inout FilterConnection) -> Void) -> FilterConnection {
        var facts = facts()
        change(&facts)
        return facts
    }

    /// A connection of which only the protocol it runs over is known.
    static let unknown = FilterConnection(
        ObservedConnection(
            id: observed.id,
            source: .sampling,
            process: .unknown(.notReported),
            transport: .tcp,
            local: .unknown(.notReported),
            remote: .unknown(.notReported),
            direction: .unknown(.notReported),
            hostName: .unknown(.notCovered),
            bytes: .unknown(.notCovered),
            firstSeen: start,
            firstSeenIsStart: false,
            lastSeen: start,
            end: nil,
            sighted: true
        ),
        coverage: ProviderCapabilities.sampling.coverage,
        destination: .shown(
            hostName: .unknown(.notCovered), address: .unknown(.notReported), port: .unknown(.notReported)
        ),
        actor: .unknown(.notReported),
        processName: .unknown(.notReported),
        session: .unknown(.notReported),
        tls: .unknown(.notCovered),
        verdict: .unknown(.notCovered),
        rule: .unknown(.notCovered),
        asOf: start
    )
}

/// A packet as a filter reads one, made by hand, so that each fact can be set on its own. `FilterPacket` is the real
/// one.
struct SamplePacket: FilterFacts {
    var actor: Observed<FilterActorNames> = .unknown(.notReported)
    var processName: Observed<ObservedString> = .unknown(.notReported)
    var pid: Observed<Int32> = .unknown(.notReported)
    var session: Observed<ObservedString?> = .unknown(.notReported)
    var hostName: Observed<ObservedString> = .known(ObservedString("registry.example.org"))
    var farAddress: Observed<FilterFarEnd<InternetAddress>?> = .known(.one(.ipv4(203, 0, 113, 7)))
    var farPort: Observed<FilterFarEnd<UInt16>?> = .known(.one(443))
    var direction: Observed<Direction> = .known(.inbound)
    var layers: Set<FilterProtocol> = [.ethernet, .ipv4, .tcp, .tls]
    var isReadToTheEnd = true
    var length: Observed<UInt64> = .known(1514)

    func uses(_ value: FilterProtocol) -> Observed<Bool> {
        if layers.contains(value) {
            return .known(true)
        }
        return isReadToTheEnd ? .known(false) : .unknown(.notReported)
    }

    var kind: FilterRecordKind {
        .packet(length: length)
    }

    static func with(_ change: (inout SamplePacket) -> Void) -> SamplePacket {
        var packet = SamplePacket()
        change(&packet)
        return packet
    }
}
