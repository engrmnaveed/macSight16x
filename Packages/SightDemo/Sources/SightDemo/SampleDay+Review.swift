// SPDX-License-Identifier: Apache-2.0

import SightNet

/// One connection that was stopped before the sample day and still waits in review: in no list of the day, no total
/// and no record of the timeline.
struct EarlierStop: Equatable {
    /// The session of the sample day whose scope stopped it, by the part its first process plays in
    /// `SampleDay.actorRows`: that of the same actor in the same project. The session that made it had ended by then.
    let scopeOf: SampleProcess

    /// The process its own session ran from, which has ended since. The number is made up.
    let pid: Int32

    /// When that process started, and when the connection was stopped, in seconds from midnight of the sample day:
    /// negative, since both are before it.
    let sessionStart: Int
    let time: Int

    /// Where it tried to go. It had no name.
    let remote: Endpoint
}

extension SampleDay {
    /// What was stopped before the sample day and still waits in review: Codex's connection to an address Sight does
    /// not recognize (the copy guide's alert, and B14's card), at 08:31 the day before.
    ///
    /// B14 writes "today" beside it. It is the day before here, since the guide's day has one stop, the hold's, and
    /// four services for Codex, none of them new (§8): a stop at 08:31 of the day itself would make those two and five.
    static let earlierStops = [
        EarlierStop(
            scopeOf: .codex, pid: 31240, sessionStart: at(8, 3) - 86400, time: at(8, 31) - 86400,
            remote: Endpoint(address: .ipv4(203, 0, 113, 42), port: 443)
        ),
    ]
}
