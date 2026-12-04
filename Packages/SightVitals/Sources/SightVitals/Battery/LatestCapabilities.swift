// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The capabilities a source last reported, an unavailable answer included, kept so its readings never claim more
/// than the sampler was told and so a request that learns nothing can repeat it.
///
/// Requests for capabilities can overlap and finish out of order. Each is numbered when it starts, and only the
/// answer to the newest request is kept, as the sampler does with the answers it receives (architecture §6.2). A
/// source that concludes on its own that it cannot read, as the sampler does when a read throws `unavailable`, numbers
/// that conclusion as a new request.
struct LatestCapabilities: Sendable {
    private var asked = 0
    private var answered = 0

    /// What the newest answered request reported, or `nil` when none has been answered.
    private(set) var reported: SourceCapabilities?

    /// The coverage table readings are held to: the newest answer's, or `nil` when it was unavailable or there is
    /// none.
    var table: [MetricName: Coverage]? {
        guard let reported, reported.isAvailable else { return nil }
        return reported.coverage
    }

    /// Numbers a new request.
    mutating func ask() -> Int {
        asked += 1
        return asked
    }

    /// Keeps a request's answer if no newer request has been answered, and reports whether it was kept.
    @discardableResult
    mutating func answer(_ ask: Int, with capabilities: SourceCapabilities) -> Bool {
        guard ask > answered else { return false }
        answered = ask
        reported = capabilities
        return true
    }
}
