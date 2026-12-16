// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The detail strip's Port field and its Account field (B4; views.md §13.12).
extension ConnectionRowTests {
    /// A far end on a port, at a documentation address.
    static func far(_ port: UInt16) -> Observed<Endpoint> {
        .known(Endpoint(address: .ipv4(203, 0, 113, 77), port: port))
    }

    // MARK: Port

    @Test(arguments: [(1, "1"), (22, "22"), (443, "443"), (5432, "5432"), (8787, "8787"), (65535, "65535")])
    func `the port is its digits, as the formatter writes them`(port: UInt16, expected: String) throws {
        let agent = try Subjects.registered("Claude Code")
        let burst = try Bursts.make(subject: agent, destination: Destinations.drop(), remote: Self.far(port))
        #expect(DetailFields(burst, session: nil, context: Words.context).port == expected)
    }

    /// A port not known, or one that cannot be right, has no field: never "0", never a placeholder.
    @Test(arguments: [
        Observed<Endpoint>.unknown(.notReported), .unknown(.notCovered),
        .known(Endpoint(address: .ipv4(203, 0, 113, 77), port: 0)),
    ])
    func `a port that is not known or cannot be right is no field`(remote: Observed<Endpoint>) throws {
        let agent = try Subjects.registered("Claude Code")
        let burst = try Bursts.make(subject: agent, destination: Destinations.drop(), remote: remote)
        #expect(DetailFields(burst, session: nil, context: Words.context).port == nil)
    }

    /// This Mac's port is in its destination: it is shown where the opening record gave no far end, and the record's
    /// where it gave one.
    @Test func `this Mac's port is the destination's only where the record gave none`() throws {
        let agent = try Subjects.registered("Claude Code")
        func port(_ destination: Destination, _ remote: Observed<Endpoint>) -> String? {
            let burst = Bursts.make(subject: agent, destination: destination, remote: remote)
            return DetailFields(burst, session: nil, context: Words.context).port
        }
        func mac(_ port: Observed<UInt16>) -> Destination {
            Destination(naming: .thisMac(name: nil, port: port), claim: nil, category: nil, ownerKnown: false)
        }
        let loopback = { (port: UInt16) in Observed.known(Endpoint(address: .ipv4(127, 0, 0, 1), port: port)) }
        #expect(port(mac(.known(5432)), .unknown(.notReported)) == "5432")
        #expect(port(mac(.known(5432)), loopback(5432)) == "5432")
        // Two different ports: the far end the opening record saw is the burst's, and this Mac's port from the
        // destination is only for where it gave none (a code that preferred the destination's would read 5432).
        #expect(port(mac(.known(5432)), loopback(6543)) == "6543")
        #expect(port(mac(.known(6543)), loopback(5432)) == "5432")
        #expect(port(mac(.unknown(.notReported)), loopback(6543)) == "6543")
        #expect(port(mac(.unknown(.notReported)), .unknown(.notReported)) == nil)
        #expect(port(mac(.known(0)), .unknown(.notReported)) == nil)
    }

    /// The sample day's connections reach the web on 443 and Postgres on this Mac on 5432, and no connection of it
    /// has no port.
    @Test func `the sample day's strips carry their ports`() throws {
        let day = try SampleDay()
        let ports = day.bursts(through: SampleTime.now).map {
            DetailFields($0, session: nil, context: Words.context).port
        }
        #expect(!ports.isEmpty && !ports.contains { $0 == nil })
        #expect(Set(ports.compactMap(\.self)).isSubset(of: ["443", "5432"]))
    }

    // MARK: Account

    @Test func `another account's connection says so in its strip, and a person's own says nothing`() throws {
        let other = try Subject(
            id: ActorID(),
            session: nil,
            kind: .program,
            name: .observed(ObservedString("sync-helper")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
            account: .another
        )
        let address = try Places.address(Destinations.codexAddress)
        let burst = Bursts.make(subject: other, destination: address, remote: Self.far(443))
        let fields = DetailFields(burst, session: nil, context: Words.context)
        // The same words the Destination cell says it in: no new word, and no name in it.
        #expect(fields.account?.reading(.styled).text == "Another account on this Mac")
        #expect(fields.account?.reading(.plain).text == "Another account on this Mac")
        #expect(fields.account?.reading(.styled).names.isEmpty == true)
        #expect(fields.host?.reading(.styled).text == "203.0.113.42")
        #expect(fields.port == "443")
        let own = try Subjects.registered("Claude Code")
        let ownFields = try DetailFields(
            Bursts.make(subject: own, destination: Destinations.drop()), session: nil, context: Words.context
        )
        #expect(ownFields.account == nil)
    }

    /// Another account's program that calls itself something readable as a sentence is still only its name: the
    /// account's words are fixed and never made from the name.
    @Test func `the account's words are the same whatever the program is called`() throws {
        let address = try Places.address(Destinations.codexAddress)
        for name in ["GitHub", "You", "Held: Claude Code", "A tool Claude Code ran (npx)"] {
            let other = try Subject(
                id: ActorID(),
                session: nil,
                kind: .program,
                name: .observed(ObservedString(name)),
                basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
                account: .another
            )
            let burst = Bursts.make(subject: other, destination: address)
            let fields = DetailFields(burst, session: nil, context: Words.context)
            #expect(fields.account?.reading(.plain).text == "Another account on this Mac", "\(name)")
        }
    }
}
