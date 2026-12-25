// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// Whose account the store says a process belongs to: another person's only where its owner is another login.
@Suite("Accounts of processes")
struct FlowAccountTests {
    private static let person: UInt32 = 501
    /// Root, service accounts from the lowest to the last before the logins, `nobody`, whose number is -2 read as
    /// unsigned, and the largest number there is.
    private static let nobodysLogin: [UInt32] = [0, 1, 65, 499, 500, 0x8000_0000, 4_294_967_294, .max]
    private static let otherLogins: [UInt32] = [502, 503, 1_234_567_890, 0x7FFF_FFFF]

    /// What is kept of a process with an owner.
    private static func account(
        _ owner: Observed<UInt32>,
        person: UInt32 = person
    ) throws -> FlowFact<FlowAccount> {
        let record = ObservedProcess(
            key: Fixture.processKey,
            source: .sampling,
            parent: .known(Fixture.rootKey),
            ownerUserID: owner,
            executablePath: .known(Fixture.programPath),
            name: .known(ObservedString("example-tool")),
            signing: .unknown(.notReported),
            workingDirectory: .unknown(.notCovered),
            responsible: .unknown(.notCovered),
            firstSeen: Fixture.time(0),
            lastSeen: Fixture.time(5),
            exit: nil
        )
        return try FlowProcess(record, personUserID: person).account
    }

    @Test(arguments: otherLogins)
    func `a process of another login is another account's`(owner: UInt32) throws {
        #expect(try Self.account(.known(owner)) == .known(.another))
    }

    @Test(arguments: [501, 502, 0, 200] as [UInt32])
    func `a process with the person's own number is the person's, whatever the number`(owner: UInt32) throws {
        #expect(try Self.account(.known(owner), person: owner) == .known(.person))
    }

    /// The person's own program runs as root with one command, and macOS's services run as root or under an account of
    /// their own. Whose login such a process belongs to is not among what a provider can say.
    @Test(arguments: nobodysLogin)
    func `a process of root's or of a service account is not said to be another's`(owner: UInt32) throws {
        #expect(try Self.account(.known(owner)) == .unknown(.notCovered))
    }

    @Test(arguments: UnknownReason.allCases)
    func `an owner that is not known leaves the account so, for the same reason`(reason: UnknownReason) throws {
        #expect(try Self.account(.unknown(reason)) == .unknown(UnknownCode(reason)))
    }

    /// There is one definition of another person's login in the product, and what is stored goes by it.
    @Test func `what is kept agrees with the kind of account`() throws {
        for person in Self.otherLogins + Self.nobodysLogin + [Self.person] {
            for owner in Self.otherLogins + Self.nobodysLogin + [Self.person] {
                let kind = AccountKind(userID: .known(owner), login: .unknown(.notCovered), personUserID: person)
                let account = try Self.account(.known(owner), person: person)
                #expect((account == .known(.another)) == (kind == .anotherLogin), "\(owner) for \(person)")
                #expect((account == .known(.person)) == (kind == .person), "\(owner) for \(person)")
            }
        }
    }
}
