// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One place among a session's top places, in words (A3, B1): what it is called, what goes under that, and how much
/// data came and went.
///
/// Its name is the session page's (`SessionPlaceRow`). Under it Glance has:
///
/// - **a recognized service's** host: the first of them, and how many more there are ("github.com and 2 more"), by the
///   timeline's rule for several names (`RowList`). None where the service was found by its address alone;
/// - **a host's or an address's** that Sight does not recognize "Not recognized", or "Not named yet" where the
///   address's own source gives no names, since no group's title says it here;
/// - **an address's on a day no source has names**, **this Mac's** and **what is not kept**, what the session's page
///   has. Of such an address it is "on a private network" where it is one of a local network, and otherwise nothing:
///   the address is all that is known of it, and nothing says that a name is still to come.
///
/// Where Sight treats the session's agent as a browser it keeps none of its places, and could: the page says so in
/// place of its rows, and here the one row there is says it, in the words the Agents list has for it
/// (`Sentence.treatedAsBrowser(_:context:)`).
///
/// Where no source of the day counts data it has no amount, and is not said to have none.
public struct TopPlaceRow: Sendable, Equatable {
    /// Which place it is. It holds a host or an address, so it is never drawn, spoken or logged.
    public let place: LedgerPlace

    /// What it is called: a service, a host, an address, "This Mac" or "Not kept".
    public let title: DestinationRow.Line

    /// What goes under the name, or `nil`.
    public let detail: DestinationRow.Line?

    /// How much came from it, "38 MB" or "at least 3.0 MB", or `nil` when that is not known. The view's arrow says
    /// which way.
    public let received: String?

    /// How much went to it, as `received`.
    public let sent: String?

    /// Both, for VoiceOver, which sees no arrow: "received 38 MB and sent 120 KB", or "not known". `nil` where no
    /// source of the day counts data: a screen draws none there, so VoiceOver says none.
    public let spoken: String?

    /// The one amount the session's page and the Now view have of it: "received 38 MB" (B1). `nil` where no source of
    /// the day counts data, and never because this one place's is not known (the lead's ruling N7 on M2-14).
    public let amount: SessionAmount?

    /// The row of a place in a session's ledger, on a day whose sources can know so much of its connections. `browser`
    /// is the session's agent where Sight treats it as a browser, and otherwise `nil`.
    init(
        _ entry: LedgerEntry,
        knowing knowledge: DayKnowledge,
        treatedAsBrowser browser: Subject?,
        context: SentenceContext
    ) {
        let page = SessionPlaceRow(entry, context: context)
        let formatter = context.formatter
        place = entry.place
        title = page.title
        detail = switch entry.destination.naming {
        case .service: Self.hosts(entry, context)
        case .address where !knowledge.names: page.detail
        case .host, .address(_, .notReported): DestinationRow.Line(RowKey.notRecognized.text())
        case .address(_, .notCovered): DestinationRow.Line(RowKey.notNamedYet.text())
        case .notKept: browser.map { DestinationRow.Line(.treatedAsBrowser($0, context: context)) } ?? page.detail
        case .thisMac: page.detail
        }
        guard knowledge.amounts else {
            (received, sent, spoken, amount) = (nil, nil, nil, nil)
            return
        }
        received = Self.size(entry.bytes.received, formatter)
        sent = Self.size(entry.bytes.sent, formatter)
        amount = SessionAmount(entry, status: page.status, formatter: formatter)
        if entry.bytes == LedgerBytes(sent: .exact(0), received: .exact(0)) {
            spoken = SessionKey.nothingMoved.text()
        } else {
            let parts = [received.map { SummaryKey.received.text($0) }, sent.map { SummaryKey.sent.text($0) }]
            spoken = JoinPhrase.list(parts.compactMap(\.self)) ?? SessionKey.amountNotKnown.text()
        }
    }

    /// The host a service was reached by, and how many more there are, or `nil` when none is known.
    private static func hosts(_ entry: LedgerEntry, _ context: SentenceContext) -> DestinationRow.Line? {
        guard let hosts = entry.kept?.hosts, let first = hosts.named.first else { return nil }
        let host = SentenceName(host: first.host, suffixes: context.suffixes)
        guard let name = host.placed(.destination, bracketed: false) else { return nil }
        let text = RowList.text(
            name,
            others: hosts.named.count - 1,
            someOnlyCounted: hosts.leftOut > 0,
            formatter: context.formatter
        )
        return DestinationRow.Line(text, .host)
    }

    /// An amount as a line says it. A known zero is one; the least there may have been is said as that, and "at least
    /// 0 bytes" says nothing.
    private static func size(_ amount: LedgerAmount, _ formatter: SightFormatter) -> String? {
        guard let number = amount.number, amount == .exact(0) || number > 0 else { return nil }
        return ConnectionForm.size(number, formatter).map { size in
            Sentence.part(size, isWhole: amount == .exact(number), leading: false)
        }
    }
}

extension TopPlaceRow: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<top place>"
}
