// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore

/// What suggests that a session runs unattended: evidence to show, never a verdict, and never an input to a scope.
///
/// Both pieces apply to command-line and service agents only. An agent in a desktop app, an editor or a browser is
/// started by `launchd` like every app is, and is meant to stay open for as long as the app does, so neither would say
/// anything about it (decision #60 f).
///
/// **What the engine passes.** `observedFor` is taken from stream time: the stream's now, less the stream's time of the
/// first sighting. Never subtract a process's start time, which is the kernel's wall clock, and never use the wall
/// clock itself. The host is the one worked out at the root's first sight.
public struct UnattendedEvidence: Sendable, Hashable, Codable {
    /// How long a session must have been seen alive, in seconds, before that counts: more than 24 hours, a starting
    /// value to check on real installs. Exactly this long does not count.
    public static let longLived: TimeInterval = 24 * 60 * 60

    /// The root's own parent was `launchd` when it was first seen. A process re-parented before that looks the same,
    /// so this is evidence of how it looked at first sight, not of how it was started.
    public let startedByLaunchd: Bool

    /// The session was seen alive for more than 24 hours, on the stream's clock.
    public let aliveForMoreThanADay: Bool

    /// Whether either piece of evidence is there.
    public var isAny: Bool {
        startedByLaunchd || aliveForMoreThanADay
    }

    /// Works out the evidence for a session of an agent used through `surface`, started from `host`, and seen alive
    /// for `observedFor` seconds. That is the stream's time since the session was first seen: no more than it has
    /// been alive, never taken from the start time in a process key.
    public init(host: SessionHost, surface: RegistryEntry.Surface, observedFor: TimeInterval) {
        let applies = Self.applies(to: surface)
        if case .launchd = host {
            startedByLaunchd = applies
        } else {
            startedByLaunchd = false
        }
        aliveForMoreThanADay = applies && observedFor > Self.longLived
    }

    private static func applies(to surface: RegistryEntry.Surface) -> Bool {
        switch surface {
        case .cli, .service: true
        case .desktop, .ide, .browser: false
        }
    }
}
