// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A day as the Agents list, Glance and the Now view have it: its connections added up, its agents and bots as rows,
/// and the moment a length of time ends at, all of one reading and one moment.
///
/// It is the one step from what a source gives to what the three places say, so that none can call an agent idle that
/// another calls working.
///
/// **While the connections are read less far than now** (`ActorsToday.isBehind`) no agent is said to be working or
/// idle: what was open or quiet when they were last read may have changed since. A row then says how long its agent has
/// run and no more. That rests on the processes alone, so the length ends where those were read through.
public struct ListedDay: Sendable {
    /// What every actor's connections add up to today.
    public let today: ActorsToday

    /// The agents and bots going on, in the Agents list's order.
    public let runs: [ListedRun]

    /// How many sessions were left out because their parts cannot be right.
    public let refused: Int

    /// The moment a length of time ends at: nothing past it was read, so none that reaches further is said.
    public let now: Date

    /// The day of a reading, asked for at `moment` by the reader's own clock.
    public init(_ reading: AgentsReading, at moment: Date) {
        let today = ActorsToday(
            reading.inputs, dayStart: reading.dayStart, connections: reading.connections, at: moment
        )
        // With no watermark nothing says how far the streams were read, so no connection is taken as evidence.
        let watermark = today.watermark ?? Watermark(
            connections: .unknown(.notReported),
            processes: .unknown(.notReported),
            now: moment
        )
        (runs, refused) = ListedRun.listed(
            reading.sessions,
            today: today,
            at: watermark,
            countedSince: reading.connectionsCountedSince
        )
        now = switch (today.isBehind, watermark.processes) {
        case let (true, .known(read)): min(read, moment)
        case (true, .unknown), (false, _): watermark.readThrough
        }
        self.today = today
    }
}

extension ListedDay: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<listed day>"
}
