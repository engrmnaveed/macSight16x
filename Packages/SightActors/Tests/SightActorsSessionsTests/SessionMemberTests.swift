// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// What a member of a session runs is decided on the agent key's bytes, as a session root is in the core. Swift's `==`
// on text calls canonically equivalent text equal, so a key that only reads like the session's agent would otherwise
// keep a session open (rule 1). The rest of the role is in `SessionEndRuleTests`.

@Suite("What a member runs, byte for byte")
struct SessionMemberTests {
    @Test(arguments: [
        // An accent written as one character, and as a letter and a combining mark.
        ("caf\u{E9}-agent", "cafe\u{301}-agent"),
        // The Kelvin sign and the letter K.
        ("\u{212A}-agent", "K-agent"),
        // The Angstrom sign and the letter A with a ring.
        ("\u{212B}-agent", "\u{C5}-agent"),
    ])
    func `a key that only reads like the session's agent is another agent`(sessionKey: String, matchKey: String) {
        // Swift's == on text calls these equal; the role is decided on bytes.
        #expect(sessionKey == matchKey)
        let session = SessionFixture.root(agent: sessionKey)

        for rule in MatchRule.allCases {
            let match = AgentMatch(agent: AgentKey(rawValue: matchKey), rule: rule)
            #expect(SessionMember.Role(match: match, in: session) == .runsSomethingElse)
        }
        // Either way round.
        let reverse = SessionFixture.root(agent: matchKey)
        let other = AgentMatch(agent: AgentKey(rawValue: sessionKey), rule: .codeSignature)
        #expect(SessionMember.Role(match: other, in: reverse) == .runsSomethingElse)
    }

    @Test func `the same bytes are the same agent, by either kind of rule`() {
        let session = SessionFixture.root(agent: "cafe\u{301}-agent")

        for rule in MatchRule.allCases {
            let match = AgentMatch(agent: AgentKey(rawValue: "cafe\u{301}-agent"), rule: rule)
            #expect(SessionMember.Role(match: match, in: session) == .runsTheAgent)
        }
    }

    @Test func `a key held in text that is not stored as UTF-8 is compared by its bytes too`() {
        // Text bridged from Foundation may not be stored contiguously as UTF-8; it is compared byte for byte all the
        // same.
        let bridged = NSString(string: "cafe\u{301}-agent") as String
        let session = SessionFixture.root(agent: "cafe\u{301}-agent")
        let same = AgentMatch(agent: AgentKey(rawValue: bridged), rule: .codeSignature)
        let lookAlike = AgentMatch(
            agent: AgentKey(rawValue: NSString(string: "caf\u{E9}-agent") as String),
            rule: .codeSignature
        )

        #expect(SessionMember.Role(match: same, in: session) == .runsTheAgent)
        #expect(SessionMember.Role(match: lookAlike, in: session) == .runsSomethingElse)
    }

    @Test func `a process the recognizer does not name runs something else`() {
        #expect(SessionMember.Role(match: nil, in: SessionFixture.root()) == .runsSomethingElse)
    }
}
