// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The coverage table a source last reported, kept so its readings never claim more than the sampler was told.
///
/// Requests for capabilities can overlap and finish out of order. Each is numbered when it starts, and only the
/// answer to the newest request is kept, as the sampler does with the answers it receives (architecture §6.2).
struct LatestCoverage: Sendable {
    private var asked = 0
    private var answered = 0

    /// The newest request's table, or `nil` when that request found nothing to read or none has been answered.
    private(set) var table: [MetricName: Coverage]?

    /// Numbers a new request.
    mutating func ask() -> Int {
        asked += 1
        return asked
    }

    /// Keeps a request's answer if no newer request has been answered, and reports whether it was kept.
    @discardableResult
    mutating func answer(_ ask: Int, with table: [MetricName: Coverage]?) -> Bool {
        guard ask > answered else { return false }
        answered = ask
        self.table = table
        return true
    }
}
