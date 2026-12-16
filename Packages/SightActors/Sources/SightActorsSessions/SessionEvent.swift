// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One thing the session seam reports, under the contract on `SessionSource` (actors-and-agents §4, "The seam").
///
/// Each session event carries the session as the engine keeps it, and the moment on the stream's clock at which the
/// seam reports it: the latest moment of the process stream it was worked out from. The session holds a project's path
/// and a host's process, so an event is never encoded or logged: printing it gives no path or name.
public enum SessionEvent: Sendable, Hashable {
    /// A session the reader did not hold: one that started, or, inside the opening or a resync, one restated as it
    /// stands. Its life may already be over: in an opening, an ended session the engine keeps; elsewhere, one that
    /// began and ended before the seam could report it. Nothing more comes for a session whose life is over.
    case opened(AgentSession, at: Date) // swiftlint:disable:this identifier_name

    /// A session the reader holds, going on, with a fact that changed. Never sent when only time moved: idle is worked
    /// out by the reader at its own "now".
    case changed(AgentSession, at: Date) // swiftlint:disable:this identifier_name

    /// A session the reader holds that ended, with its final record. Once.
    case ended(AgentSession, at: Date) // swiftlint:disable:this identifier_name

    /// The provider could not observe for a while, or this reader fell behind. Sessions may have changed between the
    /// gap's two times. A gap with the reason `subscriberFellBehind` is always followed by a resync.
    case gap(ObservationGap)

    /// The end of the opening, or of the resync that follows a gap with the reason `subscriberFellBehind`. A session
    /// the reader held going on before that gap that the resync neither restated nor ended ended inside the gap.
    case resynchronized
}

public extension SessionEvent {
    /// The session the event reports, or `nil` for a gap or a marker.
    var session: AgentSession? {
        switch self {
        case let .opened(session, _), let .changed(session, _), let .ended(session, _): session
        case .gap, .resynchronized: nil
        }
    }

    /// The moment the event reports: a session event's moment, a gap's end, or `nil` for a marker.
    var moment: Date? {
        switch self {
        case let .opened(_, moment), let .changed(_, moment), let .ended(_, moment): moment
        case let .gap(gap): gap.to
        case .resynchronized: nil
        }
    }
}
