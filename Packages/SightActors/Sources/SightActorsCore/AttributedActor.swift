// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Who the resolver says is behind a process.
public enum AttributedActor: Sendable, Codable, Hashable {
    /// An agent's session, named by the process that started it.
    case session(SessionRoot)

    /// The app whose bundle holds the program.
    ///
    /// The bundle path is a location, not an identity: anyone can name a folder `Something.app`, and macOS may
    /// run a downloaded app from a randomized temporary folder. The app's identity comes from its signature
    /// (M2-05). Never show or trust a product name taken from this path alone. Untrusted.
    case app(bundlePath: ObservedString)

    /// macOS itself: a platform program whose whole chain up to `launchd` is platform programs.
    case system

    /// Only the program is known. Untrusted.
    case program(path: ObservedString)

    /// Nothing is known about the process, and why.
    case notKnown(UnknownReason)
}
