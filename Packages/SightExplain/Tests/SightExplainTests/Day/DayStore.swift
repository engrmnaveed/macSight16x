// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet

/// A store in memory that gives a day as `FlowDayReads` says. It is as plain as it can be, and SightStore's own tests
/// hold the real one to the same (`FlowDayReadTests`).
actor DayStore: FlowDayReads {
    /// What it holds.
    private(set) var day: MadeDay
    /// What reads of connections fail with, or `nil` when they are given.
    private var closed: FlowReadError?
    /// What every read fails with.
    private var broken: FlowReadError?
    /// What happens to the store after a read, one after another.
    private var afterReads: [@Sendable (inout MadeDay) throws -> Void] = []
    /// How many parts of connections it gave.
    private(set) var parts = 0
    private var held: [CheckedContinuation<Void, Never>] = []
    private var isHeld = false

    init(_ day: MadeDay = MadeDay()) {
        self.day = day
    }

    func change(_ change: @Sendable (inout MadeDay) throws -> Void) rethrows {
        try change(&day)
    }

    func set(_ day: MadeDay) {
        self.day = day
    }

    /// Reads of connections fail with this from now on, or are given.
    func close(_ error: FlowReadError?) {
        closed = error
    }

    /// Every read fails with this from now on, or is given.
    func fail(_ error: FlowReadError?) {
        broken = error
    }

    /// Something happens to the store right after the next read of a part, or after the one that follows it.
    func afterNextPart(_ change: @escaping @Sendable (inout MadeDay) throws -> Void) {
        afterReads.append(change)
    }

    // MARK: - Holding a read

    /// Reads wait from now on until `release()`, or until the test's time is over (`LetsGoWithItsTime`).
    func hold() {
        isHeld = Holds.begin { await self.release() }
    }

    func release() {
        isHeld = false
        held.forEach { $0.resume() }
        held = []
    }

    /// How many reads wait.
    var waiting: Int {
        held.count
    }

    private func waitWhileHeld() async {
        if isHeld {
            await withCheckedContinuation { held.append($0) }
        }
    }

    // MARK: - Reading

    func day(
        from start: Date,
        after position: FlowDayPosition?,
        limit: Int
    ) async throws(FlowReadError) -> FlowDayPart {
        await waitWhileHeld()
        if let error = broken ?? closed {
            throw error
        }
        parts += 1
        let part = part(from: start, after: position, limit: limit)
        if !afterReads.isEmpty {
            do {
                try afterReads.removeFirst()(&day)
            } catch {
                throw .readFailed
            }
        }
        return part
    }

    private var frameFailure: FlowReadError?

    func failFrame(_ error: FlowReadError) {
        frameFailure = error
    }

    func frame(ofDayFrom start: Date) async throws(FlowReadError) -> FlowDayFrame {
        await waitWhileHeld()
        if let broken = broken ?? frameFailure {
            throw broken
        }
        return frame(from: start)
    }

    private func part(from start: Date, after position: FlowDayPosition?, limit: Int) -> FlowDayPart {
        var changedSince: Int64?
        var last = (seconds: -Double.infinity, number: Int64(0))
        switch position {
        case nil: break
        case let .firstSeen(seconds, number, revision): (last, changedSince) = ((seconds, number), revision)
        case let .changed(revision):
            let changed = day.rows.values.filter { $0.record.revision > revision }
                .sorted { $0.record.revision < $1.record.revision }
            let page = page(changed, limit: limit) { $0.record.revision }
            return FlowDayPart(
                page: page, position: .changed(revision: page.revision), hasMore: page.isCut, frame: frame(from: start)
            )
        }
        let rows = day.rows.values
            .filter { row in
                let facts = row.record.facts
                return facts.end.map { $0.time >= start } ?? true || facts.firstSeen >= start
            }
            .map { (seconds: $0.record.facts.firstSeen.timeIntervalSince1970, number: $0.number, row: $0) }
            .filter { ($0.seconds, $0.number) > last }
            .sorted { ($0.seconds, $0.number) < ($1.seconds, $1.number) }
        let page = page(rows.map(\.row), limit: limit) { _ in day.revision }
        let revision = changedSince ?? page.revision
        let position: FlowDayPosition = if page.isCut {
            .firstSeen(seconds: rows[limit - 1].seconds, number: rows[limit - 1].number, revision: revision)
        } else {
            .changed(revision: revision)
        }
        return FlowDayPart(
            page: page,
            position: position,
            hasMore: page.isCut || page.revision > revision,
            frame: frame(from: start)
        )
    }

    private func page(_ rows: [MadeDay.Row], limit: Int, revision: (MadeDay.Row) -> Int64) -> FlowPage {
        let kept = rows.prefix(limit)
        let isCut = rows.count > limit
        let runs = Set(kept.map(\.record.run))
        return FlowPage(
            records: kept.map(\.record),
            runs: day.runs.filter { runs.contains($0.key) },
            unreadable: isCut ? 0 : day.unreadableRows,
            revision: isCut ? kept.last.map(revision) ?? day.revision : day.revision,
            isCut: isCut
        )
    }

    private func frame(from start: Date) -> FlowDayFrame {
        let runs = day.runs.values
            .filter { record in record.progress.ended.map { $0 >= start } ?? true }
            .sorted { $0.run.started < $1.run.started }
        return FlowDayFrame(
            runs: runs,
            runsOfThisStart: Set(runs.map(\.id).filter { $0.rawValue > day.runsBefore }),
            longestIntervals: day.intervals.filter { interval in runs.contains { $0.id == interval.key } },
            gaps: day.gaps.filter { $0.to > start },
            unreadable: day.unreadableFrame,
            earliestRun: day.runs.values.map(\.run.started).min(),
            sessions: sessions,
            lastErased: day.erased.map(Clock.at),
            clockAhead: day.clockAhead
        )
    }

    /// The latest first, as many as are read of a day.
    private var sessions: FlowSessionPage {
        let latestFirst = day.sessions.sorted { $0.session.firstSeen > $1.session.firstSeen }
        return FlowSessionPage(
            sessions: Array(latestFirst.prefix(day.sessionsRead)),
            unreadable: day.unreadableSessions,
            isCut: latestFirst.count > day.sessionsRead
        )
    }
}
