// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Store time beside the Mac's clock, as one book of a day goes by it.
///
/// The two are the same but where the store did not follow the clock: a start whose clock was wrong can stay off for as
/// long as Sight runs, and so can one that carries on after what is stored ahead (store.md §7). A page says every time
/// by the Mac's clock, as the vitals' charts do. So what is stored is told with the difference added, and the day that
/// is asked for is the one that began at the person's midnight.
struct DayClock: Equatable {
    /// A difference of this many seconds or less is none, and nor is a change of it: the store follows none either.
    static let least: Double = 2

    /// A difference of a hundred years or more comes from a damaged file.
    static let most: Double = 100 * 365 * 86400

    /// How many seconds are added to a stored time: a whole number, so that every sum is exact, and a time comes back
    /// from `stored(_:)` as it was.
    let ahead: Double

    /// Goes by a difference that the store gave, or by the one a book goes by already, where the two are the same.
    init(_ ahead: Double, keeping known: DayClock? = nil) {
        let given = abs(ahead) < Self.most ? ahead : 0
        let kept = known?.ahead ?? 0
        self.ahead = abs(given - kept) > Self.least ? given.rounded() : kept
    }

    /// A stored time as the Mac's clock has it.
    func shown(_ time: Date) -> Date {
        time + ahead
    }

    /// A time of the Mac's clock as the store has it.
    func stored(_ time: Date) -> Date {
        time - ahead
    }
}
