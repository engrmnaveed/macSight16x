// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

@Suite("Account kinds")
struct AccountKindTests {
    static let person: UInt32 = 501
    static let other: UInt32 = 502
    static let root: UInt32 = 0
    /// Root, a low service account, and `nobody`, whose number is -2 read as unsigned.
    static let serviceAccounts: [UInt32] = [0, 1, 65, 499, 500, 0x8000_0000, 4_294_967_294, .max]

    /// The kind told from the user ID alone.
    static func kind(_ userID: UInt32, person: UInt32 = person) -> AccountKind {
        AccountKind(userID: .known(userID), login: .unknown(.notReported), personUserID: person)
    }

    /// The kind told with the login known, `nil` for none.
    static func kind(_ userID: Observed<UInt32>, login: UInt32?) -> AccountKind {
        AccountKind(userID: userID, login: .known(login), personUserID: person)
    }

    // MARK: The login is known

    @Test func `what the person runs as root or as someone else is the person's`() {
        for userID in [Self.root, Self.other, Self.person, 65] {
            #expect(Self.kind(.known(userID), login: Self.person) == .person, "\(userID)")
        }
    }

    @Test func `what another person runs as root or as someone else is that person's`() {
        for userID in [Self.root, Self.other, Self.person, 65] {
            #expect(Self.kind(.known(userID), login: Self.other) == .anotherLogin, "\(userID)")
        }
    }

    @Test func `a program that belongs to no login is the system's, whatever it runs as`() {
        for userID in Self.serviceAccounts + [Self.other, Self.person] {
            #expect(Self.kind(.known(userID), login: nil) == .system, "\(userID)")
        }
    }

    @Test func `a login as root or as a service account is the system's, never another person's`() {
        for login in Self.serviceAccounts {
            #expect(Self.kind(.known(Self.other), login: login) == .system, "\(login)")
        }
    }

    @Test func `the login decides where the user ID is not known`() {
        #expect(Self.kind(.unknown(.notReported), login: Self.person) == .person)
        #expect(Self.kind(.unknown(.notReported), login: Self.other) == .anotherLogin)
        #expect(Self.kind(.unknown(.notReported), login: nil) == .system)
    }

    // MARK: The login is not known

    @Test func `the person's own user ID is the person's, whatever its number`() {
        for person: UInt32 in [501, 502, 0, 200, 4_294_967_294] {
            #expect(Self.kind(person, person: person) == .person, "\(person)")
        }
    }

    @Test func `another login account starts at 501`() {
        #expect(Self.kind(502) == .anotherLogin)
        #expect(Self.kind(501, person: 502) == .anotherLogin)
        #expect(Self.kind(500) == .system)
        // An account of a company's directory has a large number.
        #expect(Self.kind(1_234_567_890) == .anotherLogin)
        #expect(Self.kind(0x7FFF_FFFF) == .anotherLogin)
    }

    @Test func `root and the service accounts are the system's, never another login`() {
        for userID in Self.serviceAccounts {
            #expect(Self.kind(userID) == .system, "\(userID)")
        }
    }

    @Test func `with neither known it is nobody's`() {
        for reason in UnknownReason.allCases {
            #expect(AccountKind(userID: .unknown(reason), login: .unknown(reason), personUserID: 501) == .notKnown)
        }
    }
}
