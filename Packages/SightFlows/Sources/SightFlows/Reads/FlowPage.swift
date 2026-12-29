// SPDX-License-Identifier: Apache-2.0

/// Stored connections, as they stood at one moment.
public struct FlowPage: Sendable, Hashable {
    /// The connections, in the order the read says.
    public let records: [FlowRecord]

    /// The runs that reported them, as they stood at the same moment: a reader takes an open connection's last sighting
    /// from its run (`FlowRunRecord.lastSeen(of:)`).
    public let runs: [FlowRunID: FlowRunRecord]

    /// How many connections of the page could not be read, as when a row is damaged. They are left out of `records`,
    /// and a reader says so rather than showing a page that looks whole. One that holds a code this version does not
    /// know, as when a later one wrote it, is not among them: it is in `records`, with that one fact not known.
    public let unreadable: Int

    /// Where a reader goes on from with the store's changes. For a page of changes, every change up to this revision is
    /// in it or in one before it; for any other page, the store's latest revision when it was read.
    public let revision: Int64

    /// Whether there was more than the read's limit.
    public let isCut: Bool

    /// Makes a page.
    public init(
        records: [FlowRecord],
        runs: [FlowRunID: FlowRunRecord],
        unreadable: Int,
        revision: Int64,
        isCut: Bool
    ) {
        self.records = records
        self.runs = runs
        self.unreadable = unreadable
        self.revision = revision
        self.isCut = isCut
    }
}

/// Stored sessions, the latest first.
public struct FlowSessionPage: Sendable, Hashable {
    /// The sessions.
    public let sessions: [FlowSessionRecord]

    /// How many could not be read. They are left out of `sessions`. One that holds a code this version does not know is
    /// in them, with that one fact not known.
    public let unreadable: Int

    /// Whether there was more than the read's limit.
    public let isCut: Bool

    /// Makes a page.
    public init(sessions: [FlowSessionRecord], unreadable: Int, isCut: Bool) {
        self.sessions = sessions
        self.unreadable = unreadable
        self.isCut = isCut
    }
}
