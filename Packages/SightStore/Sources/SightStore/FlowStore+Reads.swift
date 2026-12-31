// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet

/// The read side. Reads run outside the actor, each on its own snapshot, so a screen never waits behind a write. Every
/// time is in store time.
///
/// What can say where something connected goes through `readFarEnds`: the connections, the minutes and the hours. While
/// the file may still hold where a listed browser connected, they fail with `FlowReadError.clearing`, and so does one
/// that was under way when that began. When Sight was looking, sessions and counts of what is missing are always given.
public extension FlowStore {
    /// The connections changed after a revision, in the order they changed, each as it stands now: a connection changed
    /// twice comes once. A reader starts from a page's `revision`, or from 0 for everything, and goes on from each page
    /// it gets.
    nonisolated func changes(after revision: Int64, limit: Int) async throws(FlowReadError) -> FlowPage {
        try await readFarEnds { try $0.changes(after: revision, limit: limit) }
    }

    /// The connections a selection names that were first seen in a span, the latest first.
    nonisolated func connections(
        _ selection: FlowSelection,
        firstSeenIn span: Range<Date>,
        limit: Int
    ) async throws(FlowReadError) -> FlowPage {
        try await readFarEnds { try $0.connections(selection, firstSeenIn: span, limit: limit) }
    }

    /// Every connection with no end: open now, or left open by a run that stopped.
    nonisolated func openConnections() async throws(FlowReadError) -> FlowPage {
        try await readFarEnds { try $0.openConnections() }
    }

    /// A part of the day that began at `start`, from a position on, with what else is stored of the day at the same
    /// moment (`FlowDayPart`).
    nonisolated func day(
        from start: Date,
        after position: FlowDayPosition?,
        limit: Int
    ) async throws(FlowReadError) -> FlowDayPart {
        let runsBefore = database.time.life?.runsBefore
        return try await readFarEnds {
            try $0.day(from: start, after: position, limit: limit, runsBefore: runsBefore)
        }
    }

    /// What is stored of the day that began at `start` but its connections.
    ///
    /// Which run was the last before this start is read a moment before the rest. The two can disagree only while an
    /// erase or the first run of a start is being written, and the frame then has no run of this start, as before it
    /// had one. The next read has it.
    nonisolated func frame(ofDayFrom start: Date) async throws(FlowReadError) -> FlowDayFrame {
        let runsBefore = database.time.life?.runsBefore
        return try await read { try $0.frame(ofDayFrom: start, runsBefore: runsBefore) }
    }

    /// The runs with no end: the one going on, and any that a stop of the app left unfinished.
    nonisolated func unfinishedRuns() async throws(FlowReadError) -> [FlowRunRecord] {
        try await read { try $0.unfinishedRuns() }
    }

    /// The latest run of a source, ended or not, or `nil` when it has none.
    nonisolated func latestRun(of source: ConnectionProviderID) async throws(FlowReadError) -> FlowRunRecord? {
        try await read { try $0.latestRun(of: source) }
    }

    /// When Sight was looking, over a span: its runs, its gaps and each minute's coverage.
    nonisolated func observation(over span: Range<Date>) async throws(FlowReadError) -> FlowObservation {
        try await read { try $0.observation(over: span) }
    }

    /// A session, or `nil` when the store has none by that identifier.
    nonisolated func session(_ id: SessionID) async throws(FlowReadError) -> FlowSessionRecord? {
        try await read { try $0.session(id) }
    }

    /// The sessions going on at some time in a span, the latest first.
    nonisolated func sessions(during span: Range<Date>, limit: Int) async throws(FlowReadError) -> FlowSessionPage {
        try await read { try $0.sessions(during: span, limit: limit) }
    }

    /// What was counted in each minute that begins in a span, by who and where. It is never stale: a connection that
    /// changed a moment ago is counted as it stands now.
    nonisolated func minutes(in span: Range<Date>) async throws(FlowReadError) -> FlowRollUpPage<FlowMinute> {
        try await readFarEnds { [classifier] in try $0.minutes(in: span, classifier: classifier) }
    }

    /// What was counted in each hour that begins in a span, by who and by class of destination. It is never stale.
    nonisolated func hours(in span: Range<Date>) async throws(FlowReadError) -> FlowRollUpPage<FlowHour> {
        try await readFarEnds { [classifier] in try $0.hours(in: span, classifier: classifier) }
    }

    /// The hours that begin in a span, by their start, of which connections were counted and are no longer stored, each
    /// with how many: they grew too old, or the size cap cut them. A reader that lists connections says so for these,
    /// and never shows one as a quiet hour.
    nonisolated func missingConnections(in span: Range<Date>) async throws(FlowReadError) -> [Int64: Int] {
        try await read { try $0.missingConnections(in: span) }
    }

    /// When the connection history was last erased, or `nil` when it never was. Nothing before it is known, not even
    /// whether Sight was running, so a reader begins what it covers there.
    nonisolated func lastErased() async throws(FlowReadError) -> Date? {
        try await read { try $0.lastErased() }
    }

    /// What has no end, for a start to end, in the pipeline's time. A read that failed is a failed step of the
    /// pipeline's: it asks again.
    ///
    /// It is read while the writer is held, as a correction of store time moves what is stored and changes the
    /// difference between the two times in one write.
    nonisolated func leftOpen() async throws(FlowSinkError) -> FlowLeftovers {
        guard !database.isClosed else { throw .notOpen }
        do {
            return try await database.pool.writeWithoutTransaction { [database] connection in
                let left = try FlowReader(connection).leftovers()
                return try database.time.life?.given(left) ?? left
            }
        } catch {
            throw Self.sinkError(error, "read what was left open", reporting: writeLog)
        }
    }

    /// Reads what tells of no far end, whatever is still to be cleared.
    internal nonisolated func read<Value: Sendable>(
        _ work: @escaping @Sendable (FlowReader) throws -> Value
    ) async throws(FlowReadError) -> Value {
        guard !database.isClosed else { throw .unavailable }
        do {
            return try await database.pool.read { try work(FlowReader($0)) }
        } catch {
            Self.log.error("A flow read failed (code \(SightDatabase.resultCode(error), privacy: .public))")
            throw .readFailed
        }
    }
}
