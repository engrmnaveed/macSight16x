// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy
import Testing

@Suite("Another account's flows: the rule")
struct OtherAccountRuleTests {
    static func isOther(_ program: AccountKind, in sessions: [AccountKind] = [], allKnown: Bool = true) -> Bool {
        OtherAccountRule.isOtherAccount(program, sessions: sessions, sessionsAreAllKnown: allKnown)
    }

    @Test func `another person's program, in no session or in sessions of other logins alone, is another account's`() {
        #expect(Self.isOther(.anotherLogin))
        #expect(Self.isOther(.anotherLogin, in: [.anotherLogin]))
        #expect(Self.isOther(.anotherLogin, in: [.anotherLogin, .anotherLogin]))
    }

    @Test func `the person's, root's, a service's and an unknown user's program never is`() {
        for program in AccountKind.allCases where program != .anotherLogin {
            #expect(!Self.isOther(program), "\(program)")
            #expect(!Self.isOther(program, in: [.anotherLogin]), "\(program)")
        }
    }

    @Test func `a session started by anyone but another login keeps its limits, wherever it stands among the others`() {
        for starter in AccountKind.allCases where starter != .anotherLogin {
            #expect(!Self.isOther(.anotherLogin, in: [starter]), "\(starter)")
            #expect(!Self.isOther(.anotherLogin, in: [starter, .anotherLogin]), "\(starter)")
            #expect(!Self.isOther(.anotherLogin, in: [.anotherLogin, starter]), "\(starter)")
        }
    }

    @Test func `sessions that are not all known answer no`() {
        #expect(!Self.isOther(.anotherLogin, allKnown: false))
        #expect(!Self.isOther(.anotherLogin, in: [.anotherLogin], allKnown: false))
    }

    /// One program: the user it runs as, its login if any, and what started the sessions it is in.
    struct Program {
        let what: Comment
        let userID: UInt32
        let login: UInt32?
        var sessions: [AccountKind] = []
        /// The answer with the login known, and with the user ID alone.
        let withLogin: Bool
        let withoutLogin: Bool
    }

    static let programs = [
        Program(what: "the person's sudo", userID: 0, login: 501, withLogin: false, withoutLogin: false),
        Program(
            what: "the person's sudo inside an agent's session",
            userID: 0, login: 501, sessions: [.person], withLogin: false, withoutLogin: false
        ),
        // With the login not known this one is let off: nothing else tells it from the other person's own program.
        Program(what: "the person's su to the other", userID: 502, login: 501, withLogin: false, withoutLogin: true),
        Program(
            what: "the person's agent running a command as the other",
            userID: 502, login: 501, sessions: [.person], withLogin: false, withoutLogin: false
        ),
        Program(what: "the other's program", userID: 502, login: 502, withLogin: true, withoutLogin: true),
        // With the login not known this one is held like the person's own.
        Program(what: "the other's sudo", userID: 0, login: 502, withLogin: true, withoutLogin: false),
        Program(
            what: "the other's sudo inside the other's agent's session",
            userID: 0, login: 502, sessions: [.anotherLogin], withLogin: true, withoutLogin: false
        ),
        Program(what: "a service of macOS", userID: 0, login: nil, withLogin: false, withoutLogin: false),
        Program(what: "a service under its account", userID: 65, login: nil, withLogin: false, withoutLogin: false),
        Program(
            what: "a child of the person's agent that claims the other's login",
            userID: 502, login: 502, sessions: [.person], withLogin: false, withoutLogin: false
        ),
    ]

    @Test(arguments: programs)
    func `whose login a program belongs to decides, and where that is not known, the user it runs as`(
        _ program: Program
    ) {
        func answer(_ login: Observed<UInt32?>) -> Bool {
            let kind = AccountKind(userID: .known(program.userID), login: login, personUserID: 501)
            return Self.isOther(kind, in: program.sessions)
        }
        #expect(answer(.known(program.login)) == program.withLogin, program.what)
        #expect(answer(.unknown(.notReported)) == program.withoutLogin, program.what)
    }
}
