// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Something about a permission: who holds it, which one, and what happened (copy guide §3, from "Permission use" to
/// "Not visible").
///
/// It is not `Codable`: it is made again from the permission records of M5. Sight shows that a permission is held and,
/// where macOS reports it, when it is used; never what the app does with it.
public struct PermissionEvent: Sendable, Equatable {
    /// What happened with the permission.
    public enum Happening: Sendable, Equatable {
        /// The permission was used from this time, for as long as Sight saw it used, which is unknown where it cannot
        /// say.
        case used(from: Date, for: Observed<Duration>)
        /// The permission was given on this day.
        case granted(date: Date)
        /// The subject can do what the permission allows because it runs inside an app that holds it: an agent started
        /// in Terminal can read all files if Terminal can. The app is `through`, and is a subject of kind `app`.
        case inherited(through: Subject)
        /// The permission is held and has not been used for this long: a day or more, since the pattern counts days
        /// ("hasn't in 90 days").
        case unused(for: Duration)
        /// The permission is held, and macOS gives no signal when it is used: Sight can see the grant, not the use.
        case useNotVisible
    }

    /// The app that holds the permission, or the agent that inherits it.
    public let subject: Subject

    /// Which permission.
    public let permission: PermissionKind

    /// What happened.
    public let happening: Happening

    /// Makes a permission event, or refuses a length of time below zero, a grant unused for less than a day, or access
    /// inherited through something that is not an app.
    public init(subject: Subject, permission: PermissionKind, happening: Happening) throws(InputRefusal) {
        switch happening {
        case let .used(_, .known(length)):
            guard length >= .zero else { throw .negativeDuration }
        case let .unused(for: length):
            guard length >= .zero else { throw .negativeDuration }
            guard length >= Self.shortestUnused else { throw .unusedForLessThanADay }
        case let .inherited(through):
            guard through.kind == .app else { throw .permissionNotThroughAnApp }
        case .used(_, .unknown), .granted, .useNotVisible:
            break
        }
        self.subject = subject
        self.permission = permission
        self.happening = happening
    }
}

extension PermissionEvent {
    /// The shortest time a grant is worded as unused: a day. Under it the pattern would read "hasn't in 0 seconds" or
    /// "hasn't in 5 h" (the lead's ruling on M2-10's pull request E: refused as input).
    static let shortestUnused = Duration.seconds(86400)
}

extension PermissionEvent: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<permission event>"
}
