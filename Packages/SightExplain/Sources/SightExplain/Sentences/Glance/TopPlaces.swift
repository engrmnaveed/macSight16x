// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The places a session's data went to and came from the most, for an open row of Glance (A3) and a row of the Now
/// view (B1), and the line that stands for the rest: "11 more services in Agents".
///
/// It reads the session's own ledger (`LedgerScope.session`), as the session's page does, so the two agree. It is a
/// shorter answer than the page's (`SessionFold`): the three places with the most data in both directions together,
/// **whoever they are**. A place Sight does not recognize is therefore never put behind a service that carried less.
///
/// One whose amount is not known comes after every one whose amount is, and among such places the one with the most
/// connections comes first, then the one active last. Where connections are only sampled no place has an amount, and
/// that is the whole order (the lead's ruling on piece 1 of M2-14).
///
/// Of places that nothing of this tells apart, those Sight does not recognize come first, and then each stands by its
/// own bytes, so that no row moves by itself. Ties are common where connections are only sampled: every one that the
/// first look finds has that look's moment.
///
/// What is not kept shows besides the three, whatever it carried, and takes none of their rows, since nothing else
/// here says that Sight could not keep where a connection went.
///
/// **Its form goes by what the day can know** (`DayKnowledge`), as the page's does, and never by what a row happens to
/// hold. On a day of addresses alone this Mac is one row, after every address, however many of its ports the session
/// used and however often: the rows would have the same words, and would take the three from the addresses. Where no
/// source has names the line for the rest counts addresses alone, since a port of this Mac is no service.
public struct TopPlaces: Sendable, Equatable {
    /// How many places show, but for what is not kept.
    public static let most = 3

    /// The places that show, the most data first.
    public let rows: [TopPlaceRow]

    /// "11 more services in Agents", "At least 6 more services and 2 addresses in Agents", or "More in Agents" where
    /// how many cannot be said, or where only this Mac is out of sight on a day of addresses alone; `nil` when every
    /// place shows.
    public let more: Sentence?

    /// "Today", where the session is older than today: the figures are of today's part of it, and not of all of it, as
    /// its row in the Agents list says (`ServiceTotals.isTodaysPart`).
    ///
    /// On a day of looks it is always said: the row above then says which connections are open now, and these are the
    /// places the session used the most in the day. `nil` otherwise, and with no place to show.
    public let period: Sentence?

    /// The top places of a session's ledger, on a day whose sources can know so much of its connections.
    ///
    /// `browser` is the session's agent where Sight treats it as a browser (`AgentsReading.isTreatedAsBrowser(_:)`),
    /// and otherwise `nil`. No place of the session is kept then, and its one row says why. It has no default: with it
    /// left out the row would say that Sight couldn't keep what it doesn't.
    public init(
        _ day: LedgerDay,
        knowing knowledge: DayKnowledge,
        treatedAsBrowser browser: Subject?,
        context: SentenceContext
    ) {
        let ranked = day.entries.map(Ranked.init).sorted(by: Ranked.comesFirst).map(\.entry)
        let ordered = knowledge.isOfAddressesAlone ? Self.withThisMacLast(ranked) : ranked
        let first = Set(ordered.map(\.place).filter { !$0.isNotKept }.prefix(Self.most))
        let shown = ordered.filter { $0.place.isNotKept || first.contains($0.place) }
        rows = shown.map { TopPlaceRow($0, knowing: knowledge, treatedAsBrowser: browser, context: context) }
        let hidden = ordered.count - shown.count
        let places = SessionPlaces(day, haveNames: knowledge.names)
        more = hidden > 0 || !day.rest.isEmpty
            ? Sentence(body: Self.more(places, shown: shown, context.formatter))
            : nil
        let isOlder = day.scope.life?.start.isBefore(day.start) ?? false
        period = (isOlder || !knowledge.names) && !shown.isEmpty
            ? Sentence(body: context.formatter.day(day.start, now: day.start, context: .standalone))
            : nil
    }

    /// The places of a day of addresses alone: this Mac is one row after every other.
    private static func withThisMacLast(_ places: [LedgerEntry]) -> [LedgerEntry] {
        places.filter { !$0.place.isThisMac } + places.filter(\.place.isThisMac).withThisMacOnce(\.self)
    }

    /// The line for the places that do not show, counted as the session's page counts them (`SessionPlaces`).
    private static func more(_ all: SessionPlaces, shown: [LedgerEntry], _ formatter: SightFormatter) -> String {
        let kept = shown.filter { !$0.place.isNotKept }
        let shownAddresses = kept.count(where: \.isAddressAlone)
        let services = rest(of: all.services, shown: kept.count - shownAddresses)
        let addresses = rest(of: all.addresses, shown: shownAddresses)
        let words: String
        switch (services.number > 0, addresses.number > 0) {
        case (true, let both):
            let named = Plural.key(for: services.number, one: LedgerFoldKey.moreService, other: .moreServices)
                .text(formatter.count(services.number))
            let unnamed = Plural.key(for: addresses.number, one: AgentRowKey.address, other: .addresses)
                .text(formatter.count(addresses.number))
            words = both ? JoinPhrase.twoNames.text(named, unnamed) : named
        case (false, true):
            words = Plural.key(for: addresses.number, one: LedgerFoldKey.moreAddress, other: .moreAddresses)
                .text(formatter.count(addresses.number))
        case (false, false):
            return ActiveRunKey.moreInAgents.text()
        }
        let line = ActiveRunKey.inAgents.text(words)
        return Sentence.part(line, isWhole: services.isWhole && addresses.isWhole, leading: true)
    }

    /// How many of a count do not show, and whether that is all of them. A count that cannot be said adds none.
    private static func rest(of all: Figure<Int>, shown: Int) -> (number: Int, isWhole: Bool) {
        guard let said = all.said else { return (0, true) }
        return (said.number - shown, said.isWhole)
    }
}

/// A place with what the order reads of it.
private struct Ranked {
    let entry: LedgerEntry
    /// What it carried both ways, or `nil` when that is not known.
    let amount: UInt64?
    /// Whether it is a host or an address that Sight does not recognize.
    let isUnrecognized: Bool
    /// Orders places that nothing else tells apart, the same way every time. It has services before hosts and those
    /// before addresses, for the ledger's own limits, so it is asked last and never decides between a place that Sight
    /// recognizes and one that it does not.
    let orderBytes: [UInt8]

    init(_ entry: LedgerEntry) {
        self.entry = entry
        amount = entry.bytes.total.number
        isUnrecognized = switch entry.place.site {
        case .host, .address: true
        case .service, .thisMac, .thisMacPortNotKnown, .browsers, .webView, .notKept: false
        }
        orderBytes = entry.place.orderBytes
    }

    static func comesFirst(_ one: Ranked, _ other: Ranked) -> Bool {
        switch (one.amount, other.amount) {
        case let (mine?, theirs?) where mine != theirs:
            return mine > theirs
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            let (mine, theirs) = (one.entry, other.entry)
            if mine.connections.number != theirs.connections.number {
                return mine.connections.number > theirs.connections.number
            }
            if mine.lastActivity != theirs.lastActivity {
                return mine.lastActivity > theirs.lastActivity
            }
        case (_?, _?):
            break
        }
        guard one.isUnrecognized == other.isUnrecognized else { return one.isUnrecognized }
        return one.orderBytes.lexicographicallyPrecedes(other.orderBytes)
    }
}

extension TopPlaces: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<top places>"
}
