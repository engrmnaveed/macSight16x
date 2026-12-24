// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

extension FarEndReader {
    /// A part of the day that began at a time, from a position on.
    func day(from start: Date, after position: FlowDayPosition?, limit: Int) throws -> FlowDayPart {
        switch position {
        case nil:
            try firstSeen(
                in: start,
                after: (seconds: -.greatestFiniteMagnitude, number: 0),
                changedSince: nil,
                limit: limit
            )
        case let .firstSeen(seconds, number, revision):
            try firstSeen(in: start, after: (seconds, number), changedSince: revision, limit: limit)
        case let .changed(revision):
            try changed(in: start, since: revision, limit: limit)
        }
    }

    /// The day's connections from one on, in the order they were first seen. `revision` is the store's latest when the
    /// first of them were read, or `nil` for those: what changed after it is read once they are all there.
    private func firstSeen(
        in start: Date,
        after last: (seconds: Double, number: Int64),
        changedSince revision: Int64?,
        limit: Int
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
        return try FlowDayPart(
            page: page,
            position: position,
            hasMore: page.isCut || page.revision > revision,
            frame: reader.frame(ofDayFrom: start)
        )
    }

    private func changed(in start: Date, since revision: Int64, limit: Int) throws -> FlowDayPart {
        let page = try changes(after: revision, limit: limit)
        return try FlowDayPart(
            page: page,
            position: .changed(revision: page.revision),
            hasMore: page.isCut,
            frame: reader.frame(ofDayFrom: start)
        )
    }
}
