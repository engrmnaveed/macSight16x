// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The 4× row and the detail strip of a line whose destination is not kept (`../decisions.md` #98).
extension ConnectionRowTests {
    static func browser(account: Subject.Account = .person) throws -> Burst {
        let subject = try Subject(
            id: ActorID(),
            session: nil,
            kind: .app,
            name: .observed(ObservedString("Safari")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
            account: account
        )
        return Bursts.make(
            subject: subject,
            destination: .notKept,
            bytes: .known(ByteCounts(sent: 250_000, received: 11_250_000)),
            firstContact: .unknown(.notReported)
        )
    }

    @Test func `a destination that is not kept reads Not kept, with its amounts beside it`() throws {
        let row = try Self.row(Self.browser())
        #expect(row.destination.title.reading(.plain).text == "Not kept")
        #expect(row.destination.title.reading(.plain).names.isEmpty)
        #expect(row.destination.detail == nil)
        #expect(row.sent.text == "250 KB")
        #expect(row.received.text == "11 MB")
    }

    @Test func `its strip gives no host and no port, and says that a first contact is not kept`() throws {
        let fields = try Self.row(Self.browser()).detail
        #expect(fields.host == nil)
        #expect(fields.port == nil)
        #expect(fields.firstSeen.kind == .notKept)
        #expect(fields.firstSeen.text == "Not kept")
        #expect(fields.who.reading(.plain).text == "Safari")
        #expect(fields.tool == nil)
        #expect(fields.account == nil)
    }

    @Test func `another account's reads as that account's, with nothing beneath`() throws {
        let row = try Self.row(Self.browser(account: .another))
        #expect(row.destination.title.reading(.plain).text == "Another account on this Mac")
        #expect(row.destination.detail == nil)
        #expect(row.detail.host == nil)
        #expect(row.detail.firstSeen.kind == .notKept)
    }
}
