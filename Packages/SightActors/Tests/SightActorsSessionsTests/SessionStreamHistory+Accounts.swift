// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// The accounts the processes of a stream run as: mostly the person's, now and then another person's, root's, or not
/// read. One changes with a program or on its own, and is read late or no longer read.
extension SessionStreamHistory {
    /// What the streams reach of the accounts of sessions.
    static let ownerCases = [
        "a session of another account", "a session whose account changed", "a session whose account is not known",
        "a session that keeps an account its root's record no longer gives",
    ]

    mutating func drawOwner() -> Observed<UInt32> {
        switch owners.below(10) {
        case 0: .known(502)
        case 1: .known(0)
        case 2: .unknown(.notReported)
        default: .known(501)
        }
    }

    /// Has the process run as another account from its next change of program on, now and then.
    mutating func changeOwnerWithProgram(of key: ProcessKey) {
        guard owners.chance(20) else { return }
        let owner = drawOwner()
        world.records[key]?.ownerUserID = owner
    }

    /// Changes the account a process runs as in place of its folder, now and then. Returns whether it did.
    mutating func changeOwnerAlone(of key: ProcessKey) -> Bool {
        guard owners.chance(40) else { return false }
        let owner = drawOwner()
        guard world.records[key]?.ownerUserID != owner else { return false }
        world.runAs(key, owner)
        return true
    }
}

/// Notes what a stream reaches of the accounts of the sessions an engine keeps.
struct SessionOwnerWatch {
    private var last: [SessionRoot: Observed<UInt32>] = [:]

    /// What this session, as the engine keeps it now, reaches.
    mutating func cases(of session: AgentSession, in engine: Engine) -> Set<String> {
        let before = last.updateValue(session.owner, forKey: session.root)
        var met: Set<String> = []
        if session.accountKind(personUserID: 501) == .anotherLogin {
            met.insert("a session of another account")
        }
        if let before, before.isKnown, before != session.owner {
            met.insert("a session whose account changed")
        }
        if !session.owner.isKnown {
            met.insert("a session whose account is not known")
        } else if engine.table.process(session.root.process)?.ownerUserID.isKnown == false {
            met.insert("a session that keeps an account its root's record no longer gives")
        }
        return met
    }
}
