// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Where a kept day stands (`DayKeeping`): how far it was told, and what its source said of it last.
public struct DayStanding: Sendable {
    public let edition: BrowserSessions.Edition
    /// How far it was told.
    public let position: LedgerPosition

    /// The moment of the read that told it last: a page made again later still speaks of that moment.
    public let moment: Date

    /// How its source learns now that a connection was made, or `nil` where nothing would tell it.
    public let existence: Coverage?

    /// Whether its sources see the connections of the person's own processes and of no others.
    public let isOwnProcessesOnly: Bool

    /// The sessions that started in it.
    public let begun: [SessionStart]

    /// Why it came without its past connections, or `nil` when it has them.
    public let closed: PastClosed?

    /// Whether some of what is stored of it could not be read.
    public let hasUnreadable: Bool

    /// Whether the source had told all it had, or has more of the day to give.
    public let isWhole: Bool

    /// Where the day stands with a telling of it, read at a moment.
    init(_ told: DayTelling, at moment: Date, edition: BrowserSessions.Edition) {
        self.edition = edition
        position = told.inputs.position
        self.moment = moment
        existence = told.inputs.coverage
        isOwnProcessesOnly = told.inputs.isOwnProcessesOnly
        begun = told.begun
        closed = told.closed
        hasUnreadable = told.unreadable > 0
        isWhole = !told.inputs.hasMore
    }
}

extension DayStanding: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<day standing>"
}
