// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The program a session was recognized by: what its root process ran when the engine found the session.
///
/// It is fixed then. A root process that runs another program in its place later, or that exits, leaves it as it was.
/// When the engine could not tell which program it was, it is `notKnown`: both facts are missing, never a guess.
///
/// The path is untrusted text and may name a person's folder, so a value is never encoded or logged; printing it gives
/// no path and no name.
public struct SessionRootProgram: Sendable, Hashable {
    /// Where the program is. Untrusted.
    public let path: Observed<ObservedString>

    /// Who signed it, and how far that was checked. Only here may a missing fact come later: a signature that was not
    /// read yet when the session was found by the program's path.
    public internal(set) var signing: Observed<SigningIdentity>

    /// The program nothing is known of.
    public static let notKnown = SessionRootProgram(path: .unknown(.notReported), signing: .unknown(.notReported))

    /// Whether anything is known of the program. One the engine could tell always has the fact its session was
    /// recognized by: the path or the signature.
    public var isKnown: Bool {
        path.isKnown || signing.isKnown
    }
}

extension SessionRootProgram {
    /// The program a record gives.
    init(of record: ObservedProcess) {
        self.init(path: record.executablePath, signing: record.signing)
    }

    /// Whether a later word about the same session may give `later`: the same program, with a signature it lacked at
    /// most.
    func mayBecome(_ later: SessionRootProgram) -> Bool {
        self == later || (path.isKnown && path == later.path && !signing.isKnown)
    }
}
