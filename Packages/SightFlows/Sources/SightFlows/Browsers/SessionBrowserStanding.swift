// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What a list of browsers says of an agent's or a bot's session, by the program the session was recognized by.
///
/// Where a browser's session connects is not stored, whatever program of it connects. In any other session everything
/// is the agent's activity, a browser it starts included.
public enum SessionBrowserStanding: Sendable, Hashable, CaseIterable {
    /// The program's signature is on Sight's own list.
    case listedBySignature
    /// The person added the agent, and its program is in their default browser. That is never enough for an agent of
    /// the registry, whose places are kept whatever app its program is in.
    case inDefaultBrowser
    /// The person added the agent, and its program is in any other app on the list: one they added, an earlier default
    /// browser, or one of Sight's own, where the program's own signature is not listed.
    case inAddedApp
    /// The program is no listed browser's.
    case notABrowser
    /// It could be one's: a fact of the program that would say so is missing.
    case mayBeABrowser
    /// Nothing is known of the program.
    case rootNotKnown
    /// Where the program is could say so, and the store let go of that because it was old. Nothing that was stored
    /// until then is in doubt by it: the program was asked about for as long as the store had its place.
    case pathGoneByAge

    /// Whether the list says that the session is a browser's.
    public var isBrowser: Bool {
        switch self {
        case .listedBySignature, .inDefaultBrowser, .inAddedApp: true
        case .notABrowser, .mayBeABrowser, .rootNotKnown, .pathGoneByAge: false
        }
    }

    /// Whether where the session connects may be stored: only where it is known to be no browser's.
    public var keepsFarEnds: Bool {
        self == .notABrowser
    }

    /// Whether what is stored of where the session connected is to be cleared: wherever it may not be kept, but where
    /// the store itself let go of what would have said so. An honest agent's sessions all come to that with time.
    public var clearsFarEnds: Bool {
        !keepsFarEnds && self != .pathGoneByAge
    }
}

public extension BrowserList {
    /// What this list says of a session, by the program it was recognized by. The one answer to that question, for the
    /// pipeline, the store and the screens.
    ///
    /// - A signature of Sight's own list names it, whoever listed the agent and whatever rule recognized it.
    /// - An agent the person added is asked about the listed apps too, by where each is and by its signature, the
    ///   default browser before the others. In an app's place it is that app's only where whoever signs the app signed
    ///   it, or where nobody can tell who that is: in a browser's folder a program can be anybody's. One there whose
    ///   signature was not confirmed may be that app's (`countsAsUnread(_:)`). For such an agent a path that is missing
    ///   or was cut settles nothing else. An agent of the registry is never asked about them, and needs no path
    ///   (`../decisions.md` #141 b).
    /// - A signature that is still to come is waited for, whatever the program's file is called. One that cannot be
    ///   read leaves only that name and the place, as for any program (`keepsFarEnds(ofProgramAt:signing:)`).
    /// - Where the store let go of the path, what would be a doubt without it is `pathGoneByAge`.
    func standing(of program: FlowRootProgram) -> SessionBrowserStanding {
        let standing = standing(byWhatIsKnownOf: program)
        let isInDoubt = standing == .mayBeABrowser || standing == .rootNotKnown
        return isInDoubt && program.path.unknownCode == .notKept ? .pathGoneByAge : standing
    }

    private func standing(byWhatIsKnownOf program: FlowRootProgram) -> SessionBrowserStanding {
        guard program.isKnown else { return .rootNotKnown }
        if let signing = program.signing.value, BrowserRule.isAmong(signatures, signing) {
            return .listedBySignature
        }
        let isTold = program.session.agent.isTold
        if isTold {
            if let standing = standingByThePersonsApps(of: program) {
                return standing
            }
            guard program.path.value?.isTruncated == false else { return .mayBeABrowser }
        }
        switch program.signing {
        case .known:
            let isInDoubt = isTold && countsAsUnread(FlowProgram(path: program.path, signing: program.signing))
            return isInDoubt ? .mayBeABrowser : .notABrowser
        case .unknown(.notCovered):
            guard let path = program.path.value else { return .mayBeABrowser }
            let couldBe = isTold ? places.hold(path.untrusted.utf8) || BrowserRule.couldBeListed(path, in: self)
                : BrowserRule.couldBeOnOwnList(path, of: self)
            return couldBe ? .mayBeABrowser : .notABrowser
        case .unknown: return .mayBeABrowser
        }
    }

    /// Which app on the list a program is of, by its place there or by its signature, or `nil` where neither says one.
    private func standingByThePersonsApps(of program: FlowRootProgram) -> SessionBrowserStanding? {
        func isAmong(_ signatures: Set<BrowserSignature>) -> Bool {
            program.signing.value.map { BrowserRule.isAmong(signatures, $0) } ?? false
        }
        func isCovered(by places: BrowserPlaces) -> Bool {
            program.path.value.map { places.cover($0.untrusted.utf8, signing: program.signing) } ?? false
        }
        if isAmong(personsSignatures.ofDefault) || isCovered(by: defaultBrowsers) {
            return .inDefaultBrowser
        }
        return isAmong(personsSignatures.ofAdded) || isCovered(by: places) ? .inAddedApp : nil
    }
}

public extension FlowRootProgram {
    /// Whether what any list says of this program, now or later, goes for another word about the same session too: each
    /// fact of that one that the rule may ask for is known here, and is the same. One that only knows less is covered.
    ///
    /// Two words of one session engine never name two programs, but those of two can: a process may run another copy
    /// of an agent's program when Sight starts again.
    func covers(_ other: FlowRootProgram) -> Bool {
        guard session == other.session else { return false }
        if let given = other.signing.value {
            guard let own = signing.value, BrowserRule.isSameSigner(own, given) else { return false }
            // Of an agent of the registry the rule then asks nothing else.
            guard session.agent.isTold else { return true }
        }
        return !other.path.isKnown || BrowserRule.isSameText(path.value, other.path.value)
    }
}

private extension AgentKey {
    /// Whether the person added the agent. No registry file may use such a key (`RegistryRefusal.reservedKey`).
    var isTold: Bool {
        rawValue.utf8.starts(with: Self.toldPrefix.utf8)
    }
}
