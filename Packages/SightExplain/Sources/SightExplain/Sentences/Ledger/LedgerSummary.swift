// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the Network section says of the day as a whole, above and below its list (B9, F4): how many places this Mac
/// talked to, how many Sight does not recognize were stopped, what it may have missed, and, on a day with little to
/// list, that more will appear.
///
/// **It never says more than was seen** (hard rule 12; the lead's ruling Q7 on M2-13):
///
/// - "Today this Mac talked to 26 services." and "Nothing yet." are said only when the system told of every connection,
///   no time of the day was missed, and the connections were read up to now (`LedgerCoverage.countsEveryConnection`).
///   Otherwise it says what Sight saw: "Sight saw this Mac talk to 26 services today.", with a line for each thing that
///   may have been missed or is not read yet.
/// - A browser's places are not kept and so are not counted (`../decisions.md` #98), nor are those of a program that
///   could not be told from one in time; and another account's never are, as reached or as stopped (`../decisions.md`
///   #62 a). This Mac talked to those too, so on a day with any the sentence says what Sight saw, and a line says that
///   they are not in it. It names browsers only for a program Sight knows to be one. On a day with no names, whose list
///   is by program (`LedgerByProgram`), that holds for what was seen of a browser before it was known to be one: an
///   address that no other program used is not counted, however lately the store clears it.
/// - "Talk" is said only where some source counts what a connection carries. Where none does (`hasNoAmounts`), Sight
///   sees that a connection was open, and neither what went over it nor who opened it: "Sight saw this Mac connected to
///   214 different addresses today." They are different ones, since the list under it is by program and an address two
///   programs were connected to is in both rows.
/// - "Services" is the guide's word for every place counted. Where each one is an address with no name, they are
///   called addresses, since one service can be many of them. On a day whose source has no names at all
///   (`LedgerCoverage.hasNoNames`) this Mac's own ports are not counted: it is a day of addresses, and none of them is
///   one this Mac talked to (the lead's ruling R2 on M2-13).
public struct LedgerSummary: Sendable, Hashable {
    /// The first sentence, or `nil` when there is nothing to count and Sight cannot say that there was nothing: the
    /// page then says its state (F4, "Connections aren't visible yet."), or shows the rows it has alone.
    public let headline: Sentence?

    /// "1 address Sight doesn't recognize was stopped.", "at least" where more may have been, or `nil` when none was.
    public let stopped: Sentence?

    /// What the first sentence leaves out or may have missed, a line each.
    public let notes: [Sentence]

    /// The line under a day with nothing or one place to list (F4), or `nil`.
    public let closing: Sentence?

    /// The summary of a whole day's ledger, or `nil` for one actor's or one session's, whose page has a sentence of
    /// its own.
    ///
    /// `source` is how the source of the connections learns that one was made, which a day with no connection cannot
    /// say itself (`LedgerCoverage`), or `nil` when there is no source. It is read only on such a day.
    ///
    /// `beganAtErase` says that the day began when the person erased the activity, and not at midnight
    /// (`CoveredTime.dayStart(midnight:erased:)`), which a day cannot say itself either. The first sentence then says
    /// since when it speaks, in place of "today", and the first line why.
    public init?(_ day: LedgerDay, source: Coverage?, beganAtErase: Bool, context: SentenceContext) {
        guard day.scope == .wholeDay else { return nil }
        let erased = beganAtErase ? context.formatter.clockTime(day.start) : nil
        guard day.entries.isEmpty, day.rest.isEmpty else {
            self.init(counting: day, erased: erased, context)
            return
        }
        guard let source, source != .unavailable else {
            self.init(headline: nil, stopped: nil, notes: [], closing: nil)
            return
        }
        let isWhole = source == .exact && !day.coverage.mayHaveMissed
        let headline = erased.map { (isWhole ? LedgerSummaryKey.nothingSince : .nothingSeenSince).text($0) }
            ?? (isWhole ? LedgerSummaryKey.nothingYet : .nothingSeen).text()
        self.init(
            headline: headline,
            stopped: nil,
            notes: LedgerNotes.lines(day, counting: 0, isSampled: source == .sampled, erased: erased, context),
            closing: isWhole ? .destinationsAppear : nil
        )
    }

    /// The summary of a day with a connection in it, which began when the activity was `erased`, if it was.
    private init(counting day: LedgerDay, erased: String?, _ context: SentenceContext) {
        let counted = Counted(day)
        let isWhole = day.coverage.countsEveryConnection && !day.hasPlacesNotKept && !day.hasAnotherAccounts
        self.init(
            headline: counted.headline(isWhole: isWhole, since: erased, context.formatter),
            stopped: counted.stoppedSentence(context.formatter),
            notes: LedgerNotes.lines(day, counting: counted.places, isSampled: false, erased: erased, context),
            closing: isWhole && counted.places == 1 ? .moreAppear : nil
        )
    }

    private init(headline: String?, stopped: String?, notes: [String], closing: LedgerSummaryKey?) {
        self.headline = headline.map { Sentence(body: $0) }
        self.stopped = stopped.map { Sentence(body: $0) }
        self.notes = notes.map { Sentence(body: $0) }
        self.closing = closing.map { Sentence(body: $0.text()) }
    }
}

/// What a day's sentences count: the places of the person's own account that are kept, listed or not, and of them, on a
/// day whose source has no names, only those on the network that some program but a browser was connected to.
private struct Counted {
    let places: Int
    /// Whether there may be more places past those listed than were told apart.
    let isAtLeast: Bool
    let isAddresses: Bool
    /// Whether the day's sources count what a connection carries. Where none does, one was open and nothing says that
    /// anything went over it, so no sentence says that this Mac talked.
    let isTalk: Bool
    /// The listed places Sight does not recognize whose row reads "Stopped" or "Stopped by you".
    let stopped: Int
    /// Whether there may be more of them: in a time of the day Sight missed, or among the places not listed.
    let isStoppedAtLeast: Bool

    init(_ day: LedgerDay) {
        let isByProgram = day.coverage.hasNoNames
        // On a day by program no row has an address of a browser, whenever it was seen, so none is counted either.
        let browsers = isByProgram ? day.browsers : []
        let kept = day.entries.filter { entry in
            entry.account == .person && !entry.place.isNotKept && !(isByProgram && entry.place.isThisMac)
        }
        let listed = kept.filter { !$0.isUsed(onlyBy: browsers) }
        let rest = day.rest.filter { $0.account == .person }
        func counted(_ rest: LedgerRest) -> Int {
            rest.places.number - (isByProgram ? rest.thisMacPorts : 0)
        }
        // Whose the places past those listed are is not known, so beside a browser they only make the count the least
        // there may be. A rest that is this Mac's ports alone says nothing of the places counted.
        places = listed.count + (browsers.isEmpty ? rest.reduce(0) { $0 + counted($1) } : 0)
        isAtLeast = rest.contains { counted($0) > 0 && !($0.places.isExact && browsers.isEmpty) }
            || kept.contains { $0.users.leftOut > 0 && $0.isUsed(onlyBy: browsers) }
        // Services and named hosts are listed before addresses, so where every one listed is an address, those past
        // them are too.
        isAddresses = !listed.isEmpty && listed.allSatisfy(\.isAddressAlone)
        isTalk = !day.coverage.hasNoAmounts
        stopped = listed.count { entry in
            let status = VerdictWord(entry)
            return LedgerGroup(entry) == .unrecognized && (status == .stopped || status == .stoppedByYou)
        }
        isStoppedAtLeast = day.coverage.mayHaveMissed || rest.contains { $0.decisions.stopped > 0 }
    }

    /// The sentence that counts the places, or `nil` when there is none to count. On a day that began at an erase it
    /// says `since` when.
    func headline(isWhole: Bool, since: String?, _ formatter: SightFormatter) -> String? {
        guard places > 0 else { return nil }
        let count = formatter.count(places)
        let number = isAtLeast ? ConnectionPhrase.atLeast.text(count) : count
        let key: AgentRowKey = isAddresses
            ? Plural.key(for: places, one: .address, other: .addresses)
            : Plural.key(for: places, one: .service, other: .services)
        let phrase = key.text(number)
        guard isTalk else {
            let connected = isAddresses && places > 1 ? LedgerSummaryKey.differentAddresses.text(number) : phrase
            return since.map { LedgerSummaryKey.sawConnectedSince.text(connected, $0) }
                ?? LedgerSummaryKey.sawConnected.text(connected)
        }
        if let since {
            return (isWhole ? LedgerSummaryKey.talkedSince : .sawSince).text(phrase, since)
        }
        guard isWhole else { return LedgerSummaryKey.sawToday.text(phrase) }
        return (places == 1 ? LedgerSummaryKey.talkedSoFar : .talkedToday).text(phrase)
    }

    /// The sentence that counts the unrecognized places that were stopped, or `nil` for none.
    func stoppedSentence(_ formatter: SightFormatter) -> String? {
        guard stopped > 0 else { return nil }
        let number = formatter.count(stopped)
        return Plural.key(for: stopped, one: LedgerSummaryKey.addressStopped, other: .addressesStopped)
            .text(isStoppedAtLeast ? RowKey.atLeast.text(number) : number)
    }
}

extension LedgerDay {
    /// Whether the person's programs reached places that are not kept, a browser's or not.
    var hasPlacesNotKept: Bool {
        entries.contains { $0.account == .person && $0.place.isNotKept }
    }

    /// Whether Sight saw another account's connections in it, listed or not.
    var hasAnotherAccounts: Bool {
        entries.contains { $0.account == .another } || rest.contains { $0.account == .another }
    }
}
