// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Where a day of stored connections is read from: the store implements it (`FlowStore`, store.md §15.7), and tests
/// fake it.
///
/// It is what the pages' side of the store asks, as `FlowSink` is what the pipeline's side does. A day is any time from
/// a moment on: from midnight, or from an erase. Every time is in store time.
public protocol FlowDayReads: Sendable {
    /// A part of the day that began at `start`: up to `limit` connections, from a position on or from the day's first,
    /// with what else is stored of the day at the same moment.
    ///
    /// It fails with `FlowReadError.clearing` while where a browser connected may still have to be cleared.
    /// `frame(ofDayFrom:)` is given all the same.
    func day(
        from start: Date,
        after position: FlowDayPosition?,
        limit: Int
    ) async throws(FlowReadError) -> FlowDayPart

    /// What is stored of the day that began at `start` but its connections: it says nowhere where something connected,
    /// so it is given at any time.
    func frame(ofDayFrom start: Date) async throws(FlowReadError) -> FlowDayFrame
}
