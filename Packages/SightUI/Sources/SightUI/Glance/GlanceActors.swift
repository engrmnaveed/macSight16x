// SPDX-License-Identifier: Apache-2.0

/// What stands under the vitals in Glance: who is active now and what else is online (A3 §3, §4), or the state that
/// stands in their place (F1; docs/engineering/views.md §16.2).
///
/// `SightUI` words nothing here. Every sentence arrives made, and only the headings, the buttons with no name in them
/// and the names of the loading state are the views' own (`GlanceText`).
public enum GlanceActors: Sendable, Hashable {
    /// Nothing has been read yet. The rows are skeletons at their final size and the header's sentence waits with them,
    /// unless something needs the person; the vitals are real straight away (F1, Loading). They stand under the heading
    /// that the rows will have.
    case loading(GlanceActorsHeading)

    /// Nothing was ever online, in the words that say so: "Nothing yet. Activity appears here as soon as something on
    /// your Mac goes online." (F1, Empty). They are the caller's, since they are true only where every connection is
    /// told of.
    case empty(String)

    /// Connections cannot be seen, in the words that say so: "Connections aren't visible yet." (F1, Unavailable). There
    /// is no button: nothing here turns anything on.
    case unavailable(String)

    /// Who is active and what else is online. With neither there is no region at all: Glance is then its header, its
    /// strip and its footer.
    case listed(GlanceActorList)

    /// Whether nothing has been read yet.
    var isLoading: Bool {
        if case .loading = self {
            return true
        }
        return false
    }
}

/// A part of Glance that opens in place: one agent's or bot's row, or the line for what else is online.
public enum GlanceDisclosure: Sendable, Hashable {
    /// A row, opened to the places it reached the most.
    case row(AgentRow.Identity)
    /// The line for what else is online, opened to the programs it counts.
    case online
}

/// The agents and bots that are active now, and what else is online (A3 §3, §4).
///
/// **One part is open at a time**, so that Glance stays short, and which one is part of the value: a row's places are
/// read only once it is opened, so the caller opens it when it has them, and nothing is drawn open and empty meanwhile.
public struct GlanceActorList: Sendable, Hashable {
    /// The most rows Glance shows (A4, F1: "Four rows at most, then one line for the rest").
    public static let maximumRows = 4

    /// The part that is open, with what it opens to.
    public enum Opened: Sendable, Hashable {
        /// A row, with the places it reached the most.
        case row(AgentRow.Identity, GlancePlaces)
        /// The line for what else is online.
        case online
    }

    /// What stands over the rows.
    public let heading: GlanceActorsHeading

    /// The rows, in the caller's order.
    public let rows: [GlanceActorRow]

    /// The line for those with no row, "5 more agents and 3 bots", or `nil`. It names nobody.
    public let more: String?

    /// What else is online, or `nil` when nothing is or when that cannot be said.
    public let online: GlanceOnline?

    /// Why less may be shown than there is, in one line under the rest, or `nil`: "Sight has read connections only
    /// through 08:00, so any made since then may not be counted."
    public let notice: String?

    /// The part that is open, or `nil` when none is.
    public let open: Opened?

    /// Makes the list. A row whose identity an earlier one has is left out, and only the first four are kept: `more`
    /// counts the rest. A part that is not there, that does not open, or that would open to nothing is not open.
    public init(
        heading: GlanceActorsHeading = .activeNow,
        rows: [GlanceActorRow],
        more: String? = nil,
        online: GlanceOnline? = nil,
        notice: String? = nil,
        open: Opened? = nil
    ) {
        var known: Set<AgentRow.Identity> = []
        let kept = Array(rows.filter { known.insert($0.id).inserted }.prefix(Self.maximumRows))
        self.heading = heading
        self.rows = kept
        self.more = more
        self.online = online
        self.notice = notice
        self.open = switch open {
        case let .row(id, places)
            where !places.isEmpty && kept.contains(where: { $0.id == id && $0.opens != nil }): open
        case .online where online?.programs.isEmpty == false: open
        default: nil
        }
    }

    /// The same list with another part open, or with none for `nil`.
    public func opening(_ open: Opened?) -> GlanceActorList {
        GlanceActorList(heading: heading, rows: rows, more: more, online: online, notice: notice, open: open)
    }

    /// Whether there is nothing to show.
    var isEmpty: Bool {
        rows.isEmpty && more == nil && online == nil && notice == nil
    }

    /// The places of a row, if it is the one that is open.
    func places(of row: GlanceActorRow) -> GlancePlaces? {
        guard case let .row(id, places) = open, id == row.id else { return nil }
        return places
    }

    /// Whether the line for what else is online is open.
    var isOnlineOpen: Bool {
        open == .online
    }
}
