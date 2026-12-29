// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// Why nothing says where an agent's session connected, though its connections are listed. The caller works it out from
/// what is stored of the program that started the session and from the list of browsers in use.
public enum UnkeptPlaces: Sendable, Hashable {
    /// What makes Sight treat a program as a browser. That its app says it opens web links is no reason
    /// (`../decisions.md` #175).
    public enum BrowserGround: Sendable, Hashable, CaseIterable {
        /// Its signature is on Sight's list of browsers.
        case listedSignature
        /// It is in the person's default browser.
        case defaultBrowser
        /// It is in an app that is on the list by the person's hand: one they added, or an earlier default browser.
        case addedApp
    }

    /// Sight treats the program that started the session as a browser, and keeps no place a browser connects to
    /// (`../decisions.md` #98).
    case treatedAsBrowser(BrowserGround)

    /// Sight could not check in time which program started the session, so it may have been a browser: nothing was
    /// known of the program, or not enough to rule a listed browser out, as while its signature had not been read.
    /// These are the standings `mayBeABrowser` and `rootNotKnown` of the list of browsers.
    case notToldInTime

    /// Nothing says why any more, as when the program was on the list of browsers then and is not now, or when Sight no
    /// longer keeps where the program is. These are the standings `notABrowser` and `pathGoneByAge`.
    case noReasonNow

    /// Why, by what the list of browsers in use says of a session's program.
    init(_ standing: SessionBrowserStanding) {
        self = switch standing {
        case .listedBySignature: .treatedAsBrowser(.listedSignature)
        case .inDefaultBrowser: .treatedAsBrowser(.defaultBrowser)
        case .inAddedApp: .treatedAsBrowser(.addedApp)
        case .mayBeABrowser, .rootNotKnown: .notToldInTime
        case .notABrowser, .pathGoneByAge: .noReasonNow
        }
    }
}
