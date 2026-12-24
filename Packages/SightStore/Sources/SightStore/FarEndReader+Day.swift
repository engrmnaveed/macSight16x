// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

extension FarEndReader {
    /// A part of the day that began at a time, from a position on. `runsBefore` is the frame's
    /// (`FlowReader.frame(ofDayFrom:runsBefore:)`).
    func day(
        from start: Date,
        after position: FlowDayPosition?,
        limit: Int,
        runsBefore: Int64?
    ) throws -> FlowDayPart {
        let frame = try reader.frame(ofDayFrom: start, runsBefore: runsBefore)
        switch position {
        case nil:
            let first = (seconds: -Double.greatestFiniteMagnitude, number: Int64(0))
            return try firstSeen(in: start, after: first, changedSince: nil, limit: limit, with: frame)
        case let .firstSeen(seconds, number, revision):
            return try firstSeen(
                in: start, after: (seconds, number), changedSince: revision, limit: limit, with: frame
            )
        case let .changed(revision):
            return try changed(since: revision, limit: limit, with: frame)
        }
    }

    /// The day's connections from one on, in the order they were first seen. `revision` is the store's latest when the
    /// first of them were read, or `nil` for those: what changed after it is read once they are all there.
    private func firstSeen(
        in start: Date,
        after last: (seconds: Double, number: Int64),
        changedSince revision: Int64?,
        limit: Int,
        with frame: FlowDayFrame
    ) throws -> FlowDayPart {
        let limit = max(limit, 1)
        let rows = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.flowsOfDay), [
            "start": start.stored, "seconds": last.seconds, "id": last.number,
            "limit": FlowReader.oneMore(than: limit),
        ])
        let kept = rows.prefix(limit)
        let page = try page(kept, isCut: rows.count > limit)
        let revision = revision ?? page.revision
        let position: FlowDayPosition = if page.isCut, let last = kept.last {
            try .firstSeen(seconds: last.value("first_seen"), number: last.value("id"), revision: revision)
        } else {
            .changed(revision: revision)
        }
        return FlowDayPart(
            page: page,
            position: position,
            hasMore: page.isCut || page.revision > revision,
            frame: frame
        )
    }

    private func changed(since revision: Int64, limit: Int, with frame: FlowDayFrame) throws -> FlowDayPart {
        let page = try changes(after: revision, limit: limit)
        return FlowDayPart(
            page: page, position: .changed(revision: page.revision), hasMore: page.isCut, frame: frame
        )
    }
}
