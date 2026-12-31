// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The newest lines of Activity as the Now page shows them (B1): at most five, taken from Activity's own timeline as
/// they are, so the page says what Activity says.
///
/// Under "Since you last looked" stand those newer than the last look. With no last look, or with nothing newer, the
/// newest of today stand under "Earlier today". Lines of an earlier day are left out: a line shows a clock time alone,
/// which there would read as today's. A stretch that Sight could not see is one of the five, as in Activity, so that
/// silence there never reads as "nothing happened".
public struct NowLines: Sendable, Hashable {
    /// What stands over the lines.
    public enum Heading: Sendable, Hashable, CaseIterable {
        /// "Since you last looked".
        case sinceYouLooked
        /// "Earlier today".
        case earlierToday

        /// The heading's words.
        var words: String {
            switch self {
            case .sinceYouLooked: NowText.sinceYouLooked
            case .earlierToday: ActivityText.earlierToday
            }
        }
    }

    /// The most lines the page shows (B1).
    public static let maximumLines = 5

    /// What stands over the lines.
    public let heading: Heading
    public private(set) var unavailable: String?

    public init(unavailable: String, at moment: Date) {
        self.init(heading: .sinceYouLooked, entries: [], now: moment)
        self.unavailable = unavailable
    }

    /// The lines and the stretches that Sight could not see, newest first.
    let entries: [ActivityEntry]

    /// The moment the lines were read at, which each line's time is shown against.
    public let now: Date

    /// Picks the lines from Activity's timeline at 1×, or gives `nil` when it has none of today.
    ///
    /// - Parameters:
    ///   - timeline: Activity's own, newest first.
    ///   - lastLook: When the page was last seen, or `nil` when that is not known.
    ///   - calendar: The calendar whose midnight starts today: the formatter's, which the times are shown in.
    public init?(_ timeline: ActivityTimeline, lastLook: Date?, calendar: Calendar) {
        let midnight = calendar.startOfDay(for: timeline.now)
        let today = timeline.entries(.all).filter { $0.time >= midnight }
        let newer = lastLook.map { look in today.filter { $0.time > look } } ?? []
        guard !today.isEmpty else { return nil }
        heading = newer.isEmpty ? .earlierToday : .sinceYouLooked
        entries = Array((newer.isEmpty ? today : newer).prefix(Self.maximumLines))
        now = timeline.now
    }

    private init(heading: Heading, entries: [ActivityEntry], now: Date) {
        self.heading = heading
        self.entries = entries
        self.now = now
    }

    /// The same lines as they are shown at a later moment, or `nil` where none of them is of today any more. Nothing is
    /// picked again: what was not among them then is not now.
    public func asOf(_ moment: Date, calendar: Calendar) -> NowLines? {
        if let unavailable {
            return NowLines(unavailable: unavailable, at: moment)
        }
        let midnight = calendar.startOfDay(for: moment)
        let today = entries.filter { $0.time >= midnight }
        return today.isEmpty ? nil : NowLines(heading: heading, entries: today, now: moment)
    }
}
