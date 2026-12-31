// SPDX-License-Identifier: Apache-2.0

import SightCore

/// An app as it was found on the disk, whether it runs or not.
///
/// Every text of it is observed: an app writes its own name, and whoever puts it there names its folder.
public struct InstalledApp: Sendable, Hashable {
    /// Where its bundle is, as the kernel spells it. A running program's path is spelled the same way.
    public let place: ObservedString

    /// What it calls itself.
    public let name: ObservedString

    /// Where its own program is, spelled as `place` is.
    public let program: ObservedString

    /// Who signed that program, and how far that was checked, or `nil` where it could not be read.
    public let signing: SigningIdentity?

    /// The signature check timed out or could not start within the limit. A completed check that could
    /// not read the signature leaves this false.
    public let checkWasLimited: Bool

    /// Makes one from what was found.
    public init(place: ObservedString, name: ObservedString, program: ObservedString, signing: SigningIdentity?) {
        self.place = place
        self.name = name
        self.program = program
        self.signing = signing
        checkWasLimited = false
    }

    /// Only the place and its folder name are known when the check runs out of time or room.
    public init(uncheckedAt place: ObservedString, name: ObservedString) {
        self.place = place
        self.name = name
        program = place
        signing = nil
        checkWasLimited = true
    }
}
