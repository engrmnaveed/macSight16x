// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// What the Now page takes of Activity's day at one moment (docs/engineering/views.md §16.5).
struct NowActivity: Sendable {
    var validity: BrowserSessions.Edition?
    var browsers: Set<SessionID> {
        validity?.ids ?? []
    }

    /// Why the day cannot be told, as Activity's page says it, or `nil` when it was told. With it nothing else is
    /// known: no line here does not mean that nothing happened.
    let notice: LedgerNotice?

    /// The newest lines of today, as Activity words them, or `nil` with none.
    let lines: NowLines?

    /// When something worth a look last happened, by the newest line that says so of the whole day, or `nil` with
    /// none. "Nothing new since 09:40." goes by it, so it is never of the lines since the look alone.
    let newestNotable: Date?

    /// That Sight looks at intervals, while it does, so that short connections can be missed, or `nil`.
    let looking: Sentence?

    /// How far the connections had been read, which is as far as a person who sees these lines has looked.
    let connectionsReadThrough: Observed<Date>

    /// How many bursts were worded for it: for tests and measurement.
    let worded: Int

    /// What was told of the day.
    init(
        lines: NowLines?, newestNotable: Date?, looking: Sentence?, connectionsReadThrough: Observed<Date>, worded: Int
    ) {
        notice = nil
        self.lines = lines
        self.newestNotable = newestNotable
        self.looking = looking
        self.connectionsReadThrough = connectionsReadThrough
        self.worded = worded
    }

    static func tooMuch(at moment: Date) -> Self {
        Self(
            lines: .tooMuch(at: moment), newestNotable: nil, looking: nil,
            connectionsReadThrough: .unknown(.notReported), worded: 0
        )
    }

    /// A day that cannot be told.
    init(_ notice: LedgerNotice) {
        self.notice = notice
        lines = nil
        newestNotable = nil
        looking = nil
        connectionsReadThrough = .unknown(.notReported)
        worded = 0
    }
}

extension NowActivity: PlaceholderPrinting {
    /// A fixed placeholder. No name and no moment is ever printed.
    static let placeholder = "<Now's activity>"
}

extension NowLines {
    static func tooMuch(at moment: Date) -> NowLines {
        NowLines(unavailable: Sentence.tooMuchActivity.text, at: moment)
    }
}
