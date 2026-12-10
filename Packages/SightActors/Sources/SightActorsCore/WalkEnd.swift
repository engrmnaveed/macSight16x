// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why the walk up the parent links stopped.
public enum WalkEnd: Sendable, Codable, Hashable {
    /// It reached `launchd`, pid 1: the chain is whole.
    case launchd

    /// A process on the way did not have a known parent, and why.
    case parentUnknown(UnknownReason)

    /// A parent is not in the table and no session was remembered for it.
    case parentGone

    /// A parent did not start before its child. A reused pid, a loop in bad records, or a wall clock that was
    /// set back can each cause it.
    case parentNotOlder

    /// The walk used every link it may (`LineageResolver.depthLimit`) and was cut short, and no process on it
    /// had a remembered session. Nothing was remembered from it, and a session it found, which only the
    /// recognizer could show, is `incomplete`.
    case depthLimit

    /// The walk used every link it may and was cut short, and a process on it had a remembered session. The
    /// highest such process anchors what lies below it, which is remembered as a whole walk's would be. An
    /// answer that rests on that memory is `remembered`.
    case depthLimitAnchored

    /// The process asked about is not in the table.
    case notInTable

    /// A parent is not in the table, but a session was remembered for it.
    case remembered
}
