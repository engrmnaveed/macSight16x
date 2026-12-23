// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What a list of browsers says of an agent's or a bot's session, by the program the session was recognized by.
///
/// Where a browser's session connects is not stored, whatever program of it connects. In any other session everything
/// is the agent's activity, a browser it starts included.
public enum SessionBrowserStanding: Sendable, Hashable, CaseIterable {
    /// The program's signature is a listed browser's.
    case listedBySignature
    /// The person added the agent, and its program is in an app that macOS lists as able to open web links. An app
    /// says that of itself, so it is never enough for an agent of the registry.
    case opensWebLinks
    /// The program is no listed browser's.
    case notABrowser
    /// It could be one's: a fact of the program that would say so is missing.
    case mayBeABrowser
    /// Nothing is known of the program.
    case rootNotKnown

    /// Whether the list says that the session is a browser's.
    public var isBrowser: Bool {
        self == .listedBySignature || self == .opensWebLinks
    }

    /// Whether where the session connects may be stored: only where it is known to be no browser's.
    public var keepsFarEnds: Bool {
        self == .notABrowser
    }
}

public extension BrowserList {
    /// What this list says of a session, by the program it was recognized by. The one answer to that question, for the
    /// pipeline, the store and the screens.
    ///
    /// - A listed signature names it, whoever listed the agent and whatever rule recognized it.
    /// - An agent the person added is asked about the apps that open web links too. For it a path that is missing or
    ///   was cut settles nothing. An agent of the registry is never asked about them, and needs no path.
    /// - A signature that is still to come is waited for, whatever the program's file is called. One that cannot be
    ///   read leaves only that name, as for any program (`keepsFarEnds(ofProgramAt:signing:)`).
    func standing(of program: FlowRootProgram) -> SessionBrowserStanding {
        guard program.isKnown else { return .rootNotKnown }
        if let signing = program.signing.value, BrowserRule.isListed(signing, in: self) {
            return .listedBySignature
        }
        if program.session.agent.isTold {
            guard let path = program.path.value else { return .mayBeABrowser }
            if holds(path.untrusted.utf8) {
                return .opensWebLinks
            }
            guard !path.isTruncated else { return .mayBeABrowser }
        }
        switch program.signing {
        case .known: return .notABrowser
        case .unknown(.notCovered):
            let couldBe = program.path.value.map { BrowserRule.couldBeListed($0, in: self) } ?? true
            return couldBe ? .mayBeABrowser : .notABrowser
        case .unknown: return .mayBeABrowser
        }
    }
}

private extension AgentKey {
    /// Whether the person added the agent. No registry file may use such a key (`RegistryRefusal.reservedKey`).
    var isTold: Bool {
        rawValue.utf8.starts(with: Self.toldPrefix.utf8)
    }
}
