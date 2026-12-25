// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// What the Now page takes of Activity's day at one moment (docs/engineering/views.md §16.5).
struct NowActivity: Sendable {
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
}

extension NowActivity: PlaceholderPrinting {
    /// A fixed placeholder. No name and no moment is ever printed.
    static let placeholder = "<Now's activity>"
}
