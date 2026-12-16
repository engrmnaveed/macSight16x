// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The detail strip's Port field and its Account field (B4; views.md §13.12).
extension ConnectionRowTests {
    // MARK: Port

    @Test(arguments: [(1, "1"), (22, "22"), (443, "443"), (5432, "5432"), (8787, "8787"), (65535, "65535")])
    func `the port is its digits, as the formatter writes them`(port: UInt16, expected: String) throws {
        let agent = try Subjects.registered("Claude Code")
        let burst = try Bursts.make(
            subject: agent, destination: Destinations.drop(), remotePort: .known(port)
        )
        #expect(DetailFields(burst, session: nil, context: Words.context).port == expected)
    }

    /// A port not known, or one that cannot be right, has no field: never "0", never a placeholder.
    @Test(arguments: [
        Observed<UInt16>.unknown(.notReported), .unknown(.notCovered), .known(0),
    ])
    func `a port that is not known or cannot be right is no field`(port: Observed<UInt16>) throws {
        let agent = try Subjects.registered("Claude Code")
        let burst = try Bursts.make(subject: agent, destination: Destinations.drop(), remotePort: port)
        #expect(DetailFields(burst, session: nil, context: Words.context).port == nil)
    }

    /// This Mac's port is in its destination: the burst's key holds it, so it is shown where the records gave none.
    @Test func `this Mac's port is the destination's, and the record's port when both are known`() throws {
        let agent = try Subjects.registered("Claude Code")
        func port(_ destination: Destination, _ record: Observed<UInt16>) -> String? {
            let burst = Bursts.make(subject: agent, destination: destination, remotePort: record)
            return DetailFields(burst, session: nil, context: Words.context).port
        }
        func mac(_ port: Observed<UInt16>) -> Destination {
            Destination(naming: .thisMac(name: nil, port: port), claim: nil, category: nil, ownerKnown: false)
        }
        #expect(port(mac(.known(5432)), .unknown(.notReported)) == "5432")
        #expect(port(mac(.known(5432)), .known(5432)) == "5432")
        #expect(port(mac(.unknown(.notReported)), .unknown(.notReported)) == nil)
        #expect(port(mac(.known(0)), .unknown(.notReported)) == nil)
    }

    /// The same fields at every other part of the strip are as they were: a port added nothing to a connection's
    /// words.
    @Test func `a port changes no other field`() throws {
        let day = try SampleDay()
        let burst = try day.burst("09:26")
        #expect(burst.remotePort == .unknown(.notReported), "the sample day's records carry no port")
        let plain = DetailFields(burst, session: nil, context: Words.context)
        #expect(plain.port == nil)
        let ported = Bursts.make(
            id: burst.id.serial, subject: burst.subject, destination: burst.destination, remotePort: .known(443)
        )
        let withPort = DetailFields(ported, session: nil, context: Words.context)
        #expect(withPort.port == "443")
        #expect(withPort.who.reading(.styled).text == plain.who.reading(.styled).text)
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
        let burst = Bursts.make(subject: other, destination: address, remotePort: .known(443))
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
            let fields = DetailFields(Bursts.make(subject: other, destination: address), session: nil, context: Words.context)
            #expect(fields.account?.reading(.plain).text == "Another account on this Mac", "\(name)")
        }
    }
}
