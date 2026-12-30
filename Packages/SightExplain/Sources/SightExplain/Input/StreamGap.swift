// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A stretch of time in which a stream could not observe, which stream it was, and why, where that is known.
///
/// Records may have been missed between its two times, so nothing that was quiet then is said to have been: a line that
/// would say "nothing new" says so only when no gap lies since. It is not `Codable`: it is made again from the
/// providers' events, or from the gaps a store kept.
public struct StreamGap: Sendable, Hashable {
    /// The stream that could not observe.
    public let stream: StreamKind

    /// When it stopped observing.
    public let from: Date

    /// When it was observing again, never before `from`.
    public let to: Date

    /// Why it could not observe. A provider knows why (`GapReason`). Whoever reads a gap back from a store may not: the
    /// store's word for it can stand for two things, or be a later version's. The words then claim no reason.
    public let reason: Observed<GapReason>

    /// Makes the gap of a stream, or `nil` when it would end before it starts or either time is not a number, as for
    /// `ObservationGap`.
    public init?(stream: StreamKind, from: Date, to: Date, reason: Observed<GapReason>) {
        guard from <= to else { return nil }
        self.stream = stream
        self.from = from
        self.to = to
        self.reason = reason
    }

    /// Makes the gap of a stream from one whose reason is known, as a provider gives it.
    public init(stream: StreamKind, gap: ObservationGap) {
        self.stream = stream
        from = gap.from
        to = gap.to
        reason = .known(gap.reason)
    }

    /// Whether something may have happened in it that Sight did not see, so that a total over a time that holds it is
    /// the least there may have been. A gap whose reason is not known may always have hidden something.
    public var mayHaveMissed: Bool {
        switch reason {
        case let .known(reason): reason.mayHaveMissed
        case .unknown: true
        }
    }

    /// Whether Sight went on looking all through it, and was only at one of its two limits (`GapReason.looksWentOn`): a
    /// gap of the process stream that may have hidden a connection, and puts nothing in doubt that a look saw. So a day
    /// says when it was, and no quiet, no session's beginning and no count of commands goes by it: every look saw which
    /// programs ran.
    public var looksWentOn: Bool {
        stream == .processes && reason.map(\.looksWentOn) == .known(true)
    }

    /// Whether the looks in it left programs unread that they saw run (`GapReason.lookLimited`). Nothing says which, so
    /// of a program with no connection seen then, nobody can say that it had none. A watch at its limit is no such
    /// time: it hides only programs that no look saw at all.
    public var leftProgramsUnread: Bool {
        stream == .processes && reason == .known(.lookLimited)
    }

    /// What gaps with the same two times are put in order by, so that the order they came in says nothing: the reasons
    /// that are known before those that are not. No two reasons have the same.
    public var reasonOrder: String {
        switch reason {
        case let .known(reason): "known \(reason.rawValue)"
        case let .unknown(why): "unknown \(why.rawValue)"
        }
    }
}
