// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension AgentSession {
    /// Whose account it runs in, for the person with this user ID.
    ///
    /// By the user its root process runs as alone, since nothing says yet whose login a process belongs to. So one that
    /// runs as root is `system`, whoever began it, and is told as the person's: a program of the person's own becomes
    /// root with one command. Only `anotherLogin` is another person's.
    func accountKind(personUserID: UInt32) -> AccountKind {
        AccountKind(userID: owner, login: .unknown(.notReported), personUserID: personUserID)
    }
}

public extension SessionSnapshot {
    /// How many of the sessions that go on run in another person's login, for the person with this user ID.
    ///
    /// A page that leaves those out counts them with this. While there are any, it is not true that no agent runs.
    func goingOnInAnotherLogin(personUserID: UInt32) -> Int {
        sessions.count { !$0.life.isEnded && $0.accountKind(personUserID: personUserID) == .anotherLogin }
    }
}
