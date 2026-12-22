// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// What a filter reads of a provider's record: the other end, the protocols the record settles, and amounts that are
/// exact only when the whole of the connection was seen.
struct FilterConnectionTests {
    @Test func `the facts are the record's own`() {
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

    @Test func `byte counts are exact only when the whole of the connection was seen`() {
        func sent(_ change: (inout ObservedConnection) -> Void) -> Observed<FilterMeasure> {
            SampleConnection.facts(change).sent
        }
        let end = SampleConnection.start.addingTimeInterval(42)
        #expect(sent { _ in } == .known(FilterMeasure(exactly: 1500)))
        #expect(sent { $0.end = ConnectionEnd(time: end, isExact: true) } == .known(FilterMeasure(exactly: 1500)))
        #expect(sent { $0.end = ConnectionEnd(time: end, isExact: false) } == .known(FilterMeasure(atLeast: 1500)))
        #expect(sent { $0.sighted = false } == .known(FilterMeasure(atLeast: 1500)))
        #expect(sent { $0.firstSeenIsStart = false } == .known(FilterMeasure(atLeast: 1500)))
        let part = SampleConnection.facts { $0.firstSeenIsStart = false }
        #expect(part.received == .known(FilterMeasure(atLeast: 2_000_000)))
        #expect(part.bytes == .known(FilterMeasure(atLeast: 2_001_500)))
    }

    @Test func `a sum past what a count holds is at least the most it holds`() throws {
        let huge = SampleConnection.facts { $0.bytes = .known(ByteCounts(sent: .max, received: 1)) }
        #expect(huge.bytes == .known(FilterMeasure(atLeast: .max)))
        #expect(try answer("bytes:>1TB", huge) == .yes)
        #expect(try answer("bytes:<1TB", huge) == .no)
        let edge = SampleConnection.facts { $0.bytes = .known(ByteCounts(sent: .max, received: 0)) }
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
