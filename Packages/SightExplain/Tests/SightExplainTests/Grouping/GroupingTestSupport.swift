// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

// What the grouping tests build inputs from. Names are made up ("app-a", "api.code.example") except in the sample
// day's tests, which take the copy guide's. Hosts are under .example, addresses from the documentation ranges.

/// Times in seconds from a fixed start, so that a test reads as a timeline.
enum Clock {
    static let start = Date(timeIntervalSince1970: 1_796_774_400)

    static func at(_ seconds: Double) -> Date {
        start.addingTimeInterval(seconds)
    }
}

/// Connection records, made with a chosen identifier so that a test can send one connection's changes.
enum Flow {
    static let exact = ConnectionActivityTests.exactCoverage

    static func record(
        _ id: ConnectionID = ConnectionID(),
        subject: Subject,
        destination: Destination,
        tool: ConnectionActivity.Tool = .subjectItself,
        bytes: Observed<ByteCounts> = .known(ByteCounts(sent: 100, received: 200)),
        firstSeen: Double,
        firstSeenIsStart: Bool = true,
        lastSeen: Double? = nil,
        end: Double? = nil,
        firstContact: ConnectionActivity.FirstContact? = nil,
        verdict: Verdict? = nil,
        reason: ReasonCode? = nil,
        hold: HoldFacts? = nil,
        interval: Duration? = nil,
        direction: Observed<Direction> = .known(.outbound),
        directionInferred: Bool = false,
        remote: Observed<Endpoint>? = nil
    ) throws -> ConnectionActivity {
        let bytesCoverage: Coverage = bytes == .unknown(.notCovered) ? .unavailable : .exact
        return try ConnectionActivity(
            id: id,
            subject: subject,
            tool: tool,
            destination: destination,
            remote: remote ?? Self.remote(of: destination),
            direction: direction,
            bytes: bytes,
            firstSeen: Clock.at(firstSeen),
            firstSeenIsStart: firstSeenIsStart,
            lastSeen: Clock.at(lastSeen ?? end ?? firstSeen),
            end: end.map { ConnectionEnd(time: Clock.at($0), isExact: true) },
            firstContact: firstContact ?? Self.firstContact(with: destination),
            verdict: verdict,
            reason: reason,
            hold: hold,
            coverage: ConnectionActivityTests.coverage(
                bytes: bytesCoverage,
                direction: directionInferred ? .inferred : .exact
            ),
            interval: interval
        )
    }

    /// The far end a provider would give for a destination: the address of one that is an address alone, this Mac's
    /// loopback for one of this Mac's ports, none for one that is not kept, and otherwise a documentation address, each
    /// on port 443 unless the destination names a port. It always agrees with the destination.
    static func remote(of destination: Destination, port: UInt16 = 443) -> Observed<Endpoint> {
        switch destination.naming {
        case let .address(address, _):
            .known(Endpoint(address: address, port: port))
        case let .thisMac(_, .known(macPort)):
            .known(Endpoint(address: .ipv4(127, 0, 0, 1), port: macPort))
        case .notKept:
            .unknown(.notReported)
        default:
            .known(Endpoint(address: .ipv4(198, 51, 100, 7), port: port))
        }
    }

    /// No first contact with a destination, or, with one that is not kept, none worked out.
    static func firstContact(with destination: Destination) throws -> ConnectionActivity.FirstContact {
        let answer: Observed<Bool> = destination.naming == .notKept ? .unknown(.notReported) : .known(false)
        return try ConnectionActivity.FirstContact(forActor: answer, forMac: answer)
    }

    /// A connection that starts and ends, as one input.
    static func ended(
        _ subject: Subject,
        _ destination: Destination,
        from start: Double,
        to end: Double,
        tool: ConnectionActivity.Tool = .subjectItself
    ) throws -> BurstGrouper.Input {
        try .connection(record(subject: subject, destination: destination, tool: tool, firstSeen: start, end: end))
    }
}

/// Destinations, made up.
enum Places {
    static func service(_ key: String, host: String? = nil) throws -> Destination {
        try DestinationTests.service(key, key, host: host, category: "code-hosting")
    }

    static func host(_ name: String, claim: String? = nil) throws -> Destination {
        try Destination(
            naming: .host(DestinationTests.bound(name)),
            claim: claim.map { try Destination.ClaimedName(
                host: DestinationTests.host($0),
                source: .tlsClientHello,
                mayBeCover: false
            ) },
            category: nil,
            ownerKnown: false
        )
    }

    static func address(
        _ address: InternetAddress,
        _ reason: UnknownReason = .notReported,
        claim: String? = nil
    ) throws -> Destination {
        try Destination(
            naming: .address(address, nameUnknown: reason),
            claim: claim.map { try Destination.ClaimedName(
                host: DestinationTests.host($0),
                source: .tlsClientHello,
                mayBeCover: false
            ) },
            category: nil,
            ownerKnown: false
        )
    }

    static func thisMac(_ port: UInt16) -> Destination {
        Destination(naming: .thisMac(name: nil, port: .known(port)), claim: nil, category: nil, ownerKnown: false)
    }
}

/// Inputs other than connections.
enum Marks {
    /// Every reason a gap can come with, known or not.
    static let reasons = GapReason.allCases.map(Observed.known) + UnknownReason.allCases.map(Observed.unknown)

    /// Whether something may have been missed in a gap with a reason: always, unless it is known and says otherwise.
    static func mayHaveMissed(_ reason: Observed<GapReason>) -> Bool {
        guard case let .known(reason) = reason else { return true }
        return reason.mayHaveMissed
    }

    static func gap(
        _ from: Double,
        _ to: Double,
        _ reason: GapReason = .fellBehind,
        stream: StreamKind = .connections
    ) throws -> BurstGrouper.Input {
        try gap(from, to, because: .known(reason), stream: stream)
    }

    /// A gap whose reason may not be known.
    static func gap(
        _ from: Double,
        _ to: Double,
        because reason: Observed<GapReason>,
        stream: StreamKind = .connections
    ) throws -> BurstGrouper.Input {
        try .gap(#require(StreamGap(stream: stream, from: Clock.at(from), to: Clock.at(to), reason: reason)))
    }

    /// A stretch seen only at looks, `nil` for the end of one still going on.
    static func looks(_ from: Double, _ to: Double?, every interval: Duration? = .seconds(5)) throws -> LookedOnly {
        try #require(LookedOnly(from: Clock.at(from), to: to.map(Clock.at), interval: interval))
    }

    static func watermark(_ seconds: Double) -> BurstGrouper.Input {
        .watermark(watermark(at: seconds))
    }

    static func watermark(at seconds: Double) -> Watermark {
        Watermark(connections: .known(Clock.at(seconds)), processes: .known(Clock.at(seconds)), now: Clock.at(seconds))
    }
}

/// A burst's facts that hold no observed text, for messages a failing test prints.
func outline(_ bursts: [Burst]) -> String {
    bursts.map { burst in
        let seal = burst.seal.map { "\($0.reason) at \($0.time.timeIntervalSince(Clock.start))" } ?? "open"
        return "\(burst.id): \(burst.line.kind) \(burst.connections) connections, \(burst.openConnections) open, "
            + "first \(burst.firstSighting.time.timeIntervalSince(Clock.start)), \(seal)"
    }.joined(separator: "\n")
}

extension Burst.Line {
    /// The class alone, for test messages: a hold's identifier is not shown.
    var kind: String {
        switch self {
        case .flowing: "flowing"
        case .held: "held"
        case let .stopped(reason): "stopped (\(reason.map { "\($0.rawValue)" } ?? "no reason"))"
        }
    }
}
