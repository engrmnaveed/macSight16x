// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// What a filter reads of a provider's record: the other end as the row shows it, a direction the provider knows, the
/// protocols the record settles, and amounts that are exact only when the whole of the connection was seen.
struct FilterConnectionTests {
    @Test func `the facts are the record's own, and its far end the row's`() {
        let facts = SampleConnection.facts()
        #expect(facts.pid == .known(47102))
        #expect(facts.hostName == .known(ObservedString("API.example.com.")))
        #expect(facts.farAddress == .known(.one(.ipv4(203, 0, 113, 7))))
        #expect(facts.farPort == .known(.one(443)))
        #expect(facts.direction == .known(.outbound))
        // An unknown fact stays unknown, with its reason.
        #expect(SampleConnection.unknown.hostName == .unknown(.notCovered))
        #expect(SampleConnection.unknown.pid == .unknown(.notReported))
        #expect(SampleConnection.unknown.farPort == .unknown(.notReported))
        #expect(SampleConnection.unknown.sent == .unknown(.notCovered))
    }

    // MARK: The far end and the direction

    /// Another account's connection is shown with its address and no name (docs/decisions.md #62), whatever name the
    /// record holds.
    @Test func `a name the row leaves out is not known, though the record has it`() throws {
        let row = SampleConnection.facts(destination: .shown(
            hostName: .unknown(.notReported), address: .known(.ipv4(203, 0, 113, 7)), port: .known(443)
        ))
        for text in ["host:api.example.com", "host:*.com", "has:host", "example", "host:elsewhere.example"] {
            #expect(try answer(text, row) == .notKnown, "\(text)")
            #expect(try answer("not \(text)", row) == .notKnown, "\(text)")
        }
        #expect(try answer("address:203.0.113.7 port:443 protocol:ipv4", row) == .yes)
    }

    /// Nothing of where a browser went is known to any key; the rest of its record is read as any other's.
    @Test func `a destination that is not kept is not known to any key`() throws {
        let browser = SampleConnection.facts(destination: .notKept) {
            $0.end = ConnectionEnd(time: SampleConnection.asOf, isExact: true)
        }
        for text in [
            "host:api.example.com", "host:other.example", "address:203.0.113.7", "address:0.0.0.0/0", "address:::/0",
            "port:443", "port:>=0", "protocol:ipv4", "protocol:ipv6", "has:host", "has:address", "has:port",
            "api.example", "nothing",
        ] {
            #expect(try answer(text, browser) == .notKnown, "\(text)")
            #expect(try answer("not \(text)", browser) == .notKnown, "\(text)")
        }
        #expect(try answer("actor:claude-code dir:out protocol:tcp sent:1500 duration:90s", browser) == .yes)
        // One that is neither TCP nor UDP says no more of its port.
        let other = SampleConnection.facts(destination: .notKept) { $0.transport = .other }
        #expect(try answer("has:port", other) == .notKnown)
    }

    /// The row shows a name with whoever gave it, and `host:` reads the name.
    @Test func `a name is matched whoever gave it, the program too`() throws {
        for source in NameSource.allCases {
            let record = SampleConnection.facts {
                $0.hostName = .known(ObservedHostName(name: ObservedString("claimed.example"), source: source))
            }
            #expect(try answer("host:claimed.example", record) == .yes, "\(source)")
            #expect(try answer("not host:claimed.example", record) == .no, "\(source)")
        }
    }

    @Test func `a direction the provider only infers is not known`() throws {
        for (coverage, isKnown) in [(Coverage.exact, true), (.sampled, true), (.inferred, false)] {
            var table = SampleConnection.coverage
            table.direction = coverage
            for seen in Direction.allCases {
                let record = SampleConnection.facts(coverage: table) { $0.direction = .known(seen) }
                #expect(record.direction == (isKnown ? .known(seen) : .unknown(.notReported)))
                #expect(try answer("dir:out", record) == (isKnown ? FilterAnswer(seen == .outbound) : .notKnown))
                #expect(try answer("not dir:in", record) == (isKnown ? FilterAnswer(seen == .outbound) : .notKnown))
                #expect(try answer("has:dir", record) == (isKnown ? .yes : .notKnown))
            }
        }
        #expect(ProviderCapabilities.sampling.coverage.direction == .inferred)
    }

    /// The record of a connection that is neither TCP nor UDP says 0 where it has no port.
    @Test func `a connection with no port says no, and a real port 0 is a port`() throws {
        func record(_ transport: Transport, port: UInt16) -> FilterConnection {
            SampleConnection.facts {
                $0.transport = transport
                $0.remote = .known(Endpoint(address: .ipv4(203, 0, 113, 7), port: port))
            }
        }
        let none = record(.other, port: 0)
        #expect(none.farPort == .known(nil))
        for text in ["port:0", "port:>=0", "has:port"] {
            #expect(try answer(text, none) == .no, "\(text)")
        }
        #expect(try answer("has:address", none) == .yes)
        #expect(record(.other, port: 5).farPort == .known(.one(5)))
        #expect(record(.tcp, port: 0).farPort == .known(.one(0)))
        #expect(record(.udp, port: 0).farPort == .known(.one(0)))
    }

    // MARK: Protocols

    /// Each protocol against each transport: what the record cannot tell is not known, never no.
    @Test func `a protocol is answered only as far as the record settles it`() {
        // Over TCP, over UDP and over neither; `nil` is not known.
        let rows: [(FilterProtocol, [Bool?])] = [
            (.ethernet, [nil, nil, nil]), (.arp, [false, false, false]), (.ipv4, [true, true, true]),
            (.ipv6, [false, false, false]), (.icmp, [false, false, nil]), (.icmpv6, [false, false, nil]),
            (.tcp, [true, false, false]), (.udp, [false, true, false]), (.dns, [nil, nil, nil]),
            (.mdns, [false, nil, false]), (.dhcp, [false, nil, false]), (.tls, [true, true, true]),
            (.http, [nil, nil, nil]), (.quic, [false, nil, false]),
        ]
        #expect(rows.map(\.0) == FilterProtocol.allCases)
        for (value, answers) in rows {
            for (transport, expected) in zip([Transport.tcp, .udp, .other], answers) {
                let used = SampleConnection.facts { $0.transport = transport }.uses(value)
                #expect(used == (expected.map { .known($0) } ?? .unknown(.notCovered)), "\(value) over \(transport)")
            }
        }
    }

    @Test func `the address says the version of IP, and an IPv4-mapped one is IPv4`() throws {
        let six = SampleConnection.facts {
            $0.remote = .known(Endpoint(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 1), port: 443))
        }
        #expect(six.uses(.ipv6) == .known(true))
        #expect(six.uses(.ipv4) == .known(false))
        #expect(try answer("address:2001:db8::/32", six) == .yes)
        #expect(try answer("address:::/0", six) == .yes)
        #expect(try answer("address:0.0.0.0/0", six) == .no)
        let mapped = SampleConnection.facts {
            $0.remote = .known(Endpoint(address: .ipv6(high: 0, low: 0xFFFF_CB00_7107), port: 443))
        }
        #expect(mapped.uses(.ipv4) == .known(true))
        #expect(mapped.uses(.ipv6) == .known(false))
        for text in ["address:203.0.113.7", "address:::ffff:203.0.113.7", "address:203.0.113.0/24"] {
            #expect(try answer(text, mapped) == .yes, "\(text)")
        }
        #expect(SampleConnection.unknown.uses(.ipv4) == .unknown(.notReported))
    }

    @Test func `TLS is known used, known not used, or not known`() {
        #expect(SampleConnection.with { $0.tls = .known(nil) }.uses(.tls) == .known(false))
        #expect(SampleConnection.with { $0.tls = .unknown(.notReported) }.uses(.tls) == .unknown(.notReported))
    }

    // MARK: Amounts

    /// The connection is first seen at 0 s and last seen at 30 s; the reader's moment is 90 s.
    @Test func `a duration is exact only when both of its ends are`() throws {
        let start = SampleConnection.start
        let untilNow = try #require(FilterMeasure(from: 30000, to: 90000))
        let untilGone = try #require(FilterMeasure(from: 30000, to: 42000))
        func duration(_ change: (inout ObservedConnection) -> Void) -> Observed<FilterMeasure> {
            SampleConnection.facts(change).duration
        }
        func ended(at seconds: Double, exact: Bool) -> ConnectionEnd {
            ConnectionEnd(time: start.addingTimeInterval(seconds), isExact: exact)
        }
        // Open: so far. A provider with exact times has no looks, and one whose looks see it is the same.
        #expect(duration { _ in } == .known(FilterMeasure(exactly: 90000)))
        #expect(duration { $0.sighted = true } == .known(FilterMeasure(exactly: 90000)))
        // Open, but the looks cannot tell: it was open at 30 s, and may have been until now.
        #expect(duration { $0.sighted = false } == .known(untilNow))
        // Over: at a moment that is known, or some time after it was last seen.
        #expect(duration { $0.end = ended(at: 42, exact: true) } == .known(FilterMeasure(exactly: 42000)))
        #expect(duration { $0.end = ended(at: 42, exact: false) } == .known(untilGone))
        // It had already started when it was first seen: no less than what was seen.
        #expect(duration { $0.firstSeenIsStart = false } == .known(FilterMeasure(atLeast: 90000)))
        #expect(duration {
            $0.firstSeenIsStart = false
            $0.sighted = false
        } == .known(FilterMeasure(atLeast: 30000)))
        #expect(duration {
            $0.firstSeenIsStart = false
            $0.end = ended(at: 42, exact: true)
        } == .known(FilterMeasure(atLeast: 42000)))
        // A reader's moment from before the record was last updated does not take time away.
        #expect(SampleConnection.facts(asOf: start).duration == .known(FilterMeasure(exactly: 30000)))
    }

    @Test func `times that cannot be are not known, and never trap`() {
        let start = SampleConnection.start
        for seconds in [-1, -1e300, 1e300, Double.infinity, -Double.infinity, Double.nan] {
            let record = SampleConnection.facts {
                $0.end = ConnectionEnd(time: start.addingTimeInterval(seconds), isExact: true)
            }
            #expect(record.duration == .unknown(.notReported), "\(seconds)")
        }
        // Found gone before it was last seen.
        let reversed = SampleConnection.facts {
            $0.end = ConnectionEnd(time: start.addingTimeInterval(20), isExact: false)
        }
        #expect(reversed.duration == .unknown(.notReported))
        // Times are kept as binary fractions of a second; what is left over is not a millisecond.
        let short = SampleConnection.facts {
            $0.end = ConnectionEnd(time: start.addingTimeInterval(4.999_999_9), isExact: true)
        }
        #expect(short.duration == .known(FilterMeasure(exactly: 5000)))
    }

    @Test func `byte counts are exact only when the whole of the connection was seen`() throws {
        func sent(_ change: (inout ObservedConnection) -> Void) -> Observed<FilterMeasure> {
            SampleConnection.facts(change).sent
        }
        let end = SampleConnection.start.addingTimeInterval(42)
        #expect(sent { $0.end = ConnectionEnd(time: end, isExact: true) } == .known(FilterMeasure(exactly: 1500)))
        #expect(sent { $0.end = ConnectionEnd(time: end, isExact: false) } == .known(FilterMeasure(atLeast: 1500)))
        // Open: the count of the last report, and more may have moved since.
        #expect(sent { _ in } == .known(FilterMeasure(atLeast: 1500)))
        #expect(sent { $0.sighted = true } == .known(FilterMeasure(atLeast: 1500)))
        #expect(sent { $0.sighted = false } == .known(FilterMeasure(atLeast: 1500)))
        #expect(sent { $0.firstSeenIsStart = false } == .known(FilterMeasure(atLeast: 1500)))
        #expect(sent {
            $0.firstSeenIsStart = false
            $0.end = ConnectionEnd(time: end, isExact: true)
        } == .known(FilterMeasure(atLeast: 1500)))
        #expect(try answer("sent:>1KB", SampleConnection.facts()) == .yes)
        #expect(try answer("sent:1500", SampleConnection.facts()) == .notKnown)
        #expect(try answer("sent:<1KB", SampleConnection.facts()) == .no)
        let part = SampleConnection.facts { $0.firstSeenIsStart = false }
        #expect(part.received == .known(FilterMeasure(atLeast: 2_000_000)))
        #expect(part.bytes == .known(FilterMeasure(atLeast: 2_001_500)))
    }

    @Test func `a sum past what a count holds is at least the most it holds`() throws {
        func ended(sent: UInt64, received: UInt64) -> FilterConnection {
            SampleConnection.facts {
                $0.bytes = .known(ByteCounts(sent: sent, received: received))
                $0.end = ConnectionEnd(time: SampleConnection.asOf, isExact: true)
            }
        }
        let huge = ended(sent: .max, received: 1)
        #expect(huge.bytes == .known(FilterMeasure(atLeast: .max)))
        #expect(try answer("bytes:>1TB", huge) == .yes)
        #expect(try answer("bytes:<1TB", huge) == .no)
        let edge = ended(sent: .max, received: 0)
        #expect(edge.bytes == .known(FilterMeasure(exactly: .max)))
    }

    /// Every relation against an exact amount, one with both bounds, and one with a lower bound only, below, at and
    /// above each bound: the answer is the one every amount within the bounds gives, or "not known" when they differ.
    @Test func `a comparison with an amount between bounds is answered when all of it agrees`() throws {
        let measures: [(FilterMeasure, possible: ClosedRange<UInt64>)] = try [
            (FilterMeasure(exactly: 5), 5 ... 5), (#require(FilterMeasure(from: 4, to: 6)), 4 ... 6),
            // Nothing above 20 behaves differently from 20 against a value of at most 9.
            (FilterMeasure(atLeast: 5), 5 ... 20), (FilterMeasure(exactly: 0), 0 ... 0),
            (FilterMeasure(atLeast: 0), 0 ... 20),
        ]
        for (measure, possible) in measures {
            for value in UInt64(0) ... 9 {
                for relation in FilterRelation.allCases {
                    let each = Set(possible.map { amount in
                        switch relation {
                        case .equal: amount == value
                        case .less: amount < value
                        case .lessOrEqual: amount <= value
                        case .greater: amount > value
                        case .greaterOrEqual: amount >= value
                        }
                    })
                    let expected = each == [true] ? FilterAnswer.yes : each == [false] ? .no : .notKnown
                    let found = FilterComparison(relation, value).answer(for: measure)
                    #expect(found == expected, "\(measure) \(relation.rawValue)\(value)")
                }
            }
        }
        #expect(FilterMeasure(from: 6, to: 5) == nil)
        #expect(FilterMeasure(from: 5, to: 5) == FilterMeasure(exactly: 5))
    }
}
