// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Who signs the programs of an app that is on the list of browsers.
public enum BrowserSigner: Sendable, Hashable {
    /// A team, by its identifier.
    case team(String)
    /// macOS itself, for an app that is part of it. Its programs name no team.
    case macOS
    /// Nobody can tell, as of an app that no team signed.
    case notKnown
}

/// Where an app on the list of browsers is, and who signs its programs.
public struct BrowserPlace: Sendable, Hashable {
    /// The path's bytes, with no slash at the end. Untrusted.
    let path: [UInt8]

    /// Who signs them.
    let signer: BrowserSigner

    /// The place of an app of Sight's own list, with the signer that is listed for it. The app's own signature need not
    /// have been read.
    public init(_ app: BrowserApp, signer: BrowserSigner) {
        self.init(path: Array(app.place.untrusted.utf8), signer: signer)
    }

    /// The place of an app of the person's. Its signer is the team of its own program, where that is known.
    init(_ app: BrowserApp) {
        self.init(app, signer: app.signature?.teamIdentifier.map(BrowserSigner.team) ?? .notKnown)
    }

    init(path: [UInt8], signer: BrowserSigner) {
        self.path = path
        self.signer = signer
    }
}

extension BrowserPlace: RedactedPrinting {
    /// A fixed placeholder. The path is never printed.
    public static let placeholder = "<browser place>"
}
