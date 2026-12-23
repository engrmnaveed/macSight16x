// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// `has:` asks whether the thing is there: yes when it is known to be, no when it is known not to be, and not known
/// otherwise. `FilterEvaluatorTests` holds what it says of a packet and of a key of the other kind of record.
struct FilterHasTests {
    private static let keys = FilterKey.allCases.filter { $0 != .has && $0.subjects.contains(.connections) }

    @Test func `has says whether the thing is there, and not known when Sight never learned it`() throws {
        for key in Self.keys {
            #expect(try answer("has:\(key.rawValue)", SampleConnection.facts()) == .yes, "\(key)")
            #expect(try answer("not has:\(key.rawValue)", SampleConnection.facts()) == .no, "\(key)")
        }
        // The transport is always known, and so is that some time has passed.
        for key in Self.keys where key != .protocol && key != .duration {
            #expect(try answer("has:\(key.rawValue)", SampleConnection.unknown) == .notKnown, "\(key)")
            #expect(try answer("not has:\(key.rawValue)", SampleConnection.unknown) == .notKnown, "\(key)")
        }
        #expect(try answer("has:protocol has:duration", SampleConnection.unknown) == .yes)
        // A name that was cut is still a name.
        #expect(try answer("has:host", SampleConnection.with { $0.hostName = .known(cut("a")) }) == .yes)
    }

    /// Known to be in no session, to be under no rule, to use no TLS, and to have no address or port.
    @Test func `has says no of a thing known not to be there`() throws {
        let plain = SampleConnection.with {
            $0.session = .known(nil)
            $0.rule = .known(nil)
            $0.tls = .known(nil)
            $0.farAddress = .known(nil)
            $0.farPort = .known(nil)
        }
        for key in ["session", "rule", "tls", "address", "port"] {
            #expect(try answer("has:\(key)", plain) == .no, "\(key)")
            #expect(try answer("not has:\(key)", plain) == .yes, "\(key)")
        }
    }

    @Test func `has tls asks what protocol tls asks, and tls none finds the others`() throws {
        for tls in [.known(.tls13), .known(nil), .unknown(.notReported)] as [Observed<TLSProtocolVersion?>] {
            let record = SampleConnection.with { $0.tls = tls }
            #expect(try answer("has:tls", record) == answer("protocol:tls", record))
            #expect(try answer("has:tls", record) == !answer("tls:none", record))
        }
    }

    @Test func `each amount answers for itself, and the sum only when both of its parts are known`() throws {
        let sentAlone = SampleConnection.with { $0.received = .unknown(.notReported) }
        #expect(try answer("has:sent", sentAlone) == .yes)
        #expect(try answer("has:received", sentAlone) == .notKnown)
        #expect(try answer("has:bytes", sentAlone) == .notKnown)
        let receivedAlone = SampleConnection.with { $0.sent = .unknown(.notReported) }
        #expect(try answer("has:sent", receivedAlone) == .notKnown)
        #expect(try answer("has:received", receivedAlone) == .yes)
        #expect(try answer("has:bytes", receivedAlone) == .notKnown)
    }

    /// Nothing says that a connection had no name, only that Sight has none, so no filter lists those it could not
    /// check. The count holds them apart instead.
    @Test func `the records with no known host are in the count's third part, not in a filter`() throws {
        let records = [SampleConnection.facts(), SampleConnection.unknown, SampleConnection.unknown]
        #expect(try FilterEvaluator(parsed("has:host")).count(records) == FilterCount(matching: 1, notKnown: 2))
        #expect(try FilterEvaluator(parsed("not has:host")).count(records) == FilterCount(notMatching: 1, notKnown: 2))
    }
}
