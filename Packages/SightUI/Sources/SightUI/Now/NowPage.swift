// SPDX-License-Identifier: Apache-2.0

/// What the Now page shows over the vitals (B1; docs/engineering/views.md §16.4): the status, and the agents that run
/// with the newest lines of Activity beside them, or the state that stands in their place.
///
/// `SightUI` words nothing here. Every sentence arrives made, and only the headings, the link and the names of the
/// loading state are the views' own (`NowText`). The vitals are not in it: they change each second, and are given to
/// the view beside the page.
public struct NowPage: Sendable, Hashable {
    /// What stands between the status and the vitals.
    public enum Content: Sendable, Hashable {
        /// Nothing has been read yet: skeletons at their final size, under the heading that the agents will have.
        case loading(NowActorsHeading)

        /// Nothing was ever online, in the words that say so: "Nothing yet. Activity appears here as soon as something
        /// on your Mac goes online." They are the caller's, since they are true only where every connection is told of.
        case empty(String)

        /// Connections cannot be seen, in the words that say so: "Connections aren't visible yet." There is no button:
        /// nothing here turns anything on.
        case unavailable(String)

        /// What the day has. With nothing to show the status and the vitals meet, and nothing is said in between.
        case listed(NowDay)
    }

    /// The status sentence and its second line, or `nil` while it is not known yet.
    public let status: GlanceStatus?

    /// What stands between the status and the vitals.
    public let content: Content

    /// Makes the page.
    public init(status: GlanceStatus?, content: Content) {
        self.status = status
        self.content = content
    }
}

/// What the Now page has of a day: who runs, what happened last, and why that may be less than there is.
public struct NowDay: Sendable, Hashable {
    /// The agents and bots that run.
    public let actors: NowActorList

    /// The newest lines of Activity, or `nil` with none of today.
    public let lines: NowLines?

    /// Why less may be shown than there is, in one line under the rest, or `nil`: "Sight has read connections only
    /// through 08:00, so any made since then may not be counted."
    public let notice: String?

    /// Makes a day.
    public init(actors: NowActorList, lines: NowLines? = nil, notice: String? = nil) {
        self.actors = actors
        self.lines = lines
        self.notice = notice
    }

    /// Whether there is nothing to show.
    var isEmpty: Bool {
        actors.isEmpty && lines == nil && notice == nil
    }
}
