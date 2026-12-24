// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a place of the ledger says it is.
struct LedgerPlaceTests {
    static let portNotKnown = Destination(
        naming: .thisMac(name: nil, port: .unknown(.notReported)), claim: nil, category: nil, ownerKnown: false
    )

    /// What is a port of this Mac is left out of every count of addresses, so each kind of place has to say which it
    /// is, whoever's it is.
    @Test(arguments: [Subject.Account.person, .another])
    func `this Mac's ports are its own, known or not, and nothing else is`(account: Subject.Account) throws {
        let own = [Places.thisMac(5432), Self.portNotKnown]
        #expect(own.allSatisfy { LedgerPlace($0, account: account).isThisMac })
        let others = try [
            Places.service("svc-a"), Places.host("api.a.example"), LedgerWords.address(1, .notCovered), .ofBrowser,
            .notKept,
        ]
        #expect(!others.contains { LedgerPlace($0, account: account).isThisMac })
    }
}
