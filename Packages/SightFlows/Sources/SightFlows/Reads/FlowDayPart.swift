// SPDX-License-Identifier: Apache-2.0

/// How far a reader has a day's connections. It gets one with each part and gives it back as it is for the next.
public enum FlowDayPosition: Sendable, Hashable {
    /// The day's connections are read up to one, in the order they were first seen: when that was, in Unix seconds as
    /// they are stored, and the store's number for it. What has changed after `revision` since then comes at the end.
    case firstSeen(seconds: Double, number: Int64, revision: Int64)
    /// All of the day's connections were read, and so was every change up to this revision.
    case changed(revision: Int64)
}

/// A part of a day, as the store stood at one moment (`FlowDayReads`).
///
/// A day's connections are those first seen in it, and of those first seen before, the ones that have not ended or
/// ended in it. They come in the order they were first seen, however long that takes. What changed in the meantime
/// comes after them, and then what changes from there on, each time in the order it changed. So:
///
/// - One that changed while the day was being read can come twice, and says the same both times if nothing changed
///   between them: `FlowRecord.revision` tells.
/// - Of what changed, everything comes, whether or not it is of the day. A connection that was in the day no longer has
///   to be, since a correction of the store's clock moves what was stored (store.md §7).
/// - That the history was erased between two parts is told only by `FlowDayFrame.lastErased`. A reader that sees it
///   change drops the parts it has and begins the day again, or it would go on showing what was erased.
public struct FlowDayPart: Sendable, Hashable {
    /// The connections of this part.
    public let page: FlowPage

    /// Where to go on from.
    public let position: FlowDayPosition

    /// Whether there is more to read now, so that the day is not yet whole.
    public let hasMore: Bool

    /// What else is stored of the day.
    public let frame: FlowDayFrame

    /// Makes a part.
    public init(page: FlowPage, position: FlowDayPosition, hasMore: Bool, frame: FlowDayFrame) {
        self.page = page
        self.position = position
        self.hasMore = hasMore
        self.frame = frame
    }
}
