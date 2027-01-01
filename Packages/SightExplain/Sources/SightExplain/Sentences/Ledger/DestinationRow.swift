// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One place of the destinations list in words (B9): its group, where it is, who used it, how much data moved, when it
/// was first seen and what the policy did.
///
/// - **A recognized service** is titled by its name with its owner beside it, both only from the knowledge base.
/// - **A host or an address Sight does not recognize** is titled by itself, with what it is beneath. A host is only one
///   tied to its address: a name a program claimed is in no entry of the ledger.
/// - **This Mac** reads "This Mac", with the name the knowledge base gives what listens there, or "this Mac only". Its
///   port is the open row's (`lines(_:context:)`).
/// - **The browsers' row** reads "Not kept", since Sight keeps no place a browser reached (`../decisions.md` #98). So
///   does the row of the programs that could not be told from a browser in time, whose words name no browser.
/// - **Another account's place** reads "Another account on this Mac" over the address alone, with no site name and no
///   program named, and its status is always "Seen only" (`../decisions.md` #62 a).
///
/// It decides no color and no layout, and it is made from facts only: every name keeps its span, so a view draws it in
/// a style of its own and never searches the text.
public struct DestinationRow: Sendable, Equatable {
    /// What a line of the Service column holds, which picks its type and where it may be cut.
    public enum Content: Sendable, Hashable, CaseIterable {
        /// Words, or a name from the knowledge base.
        case words
        /// A host: observed text.
        case host
        /// An address, written from its bytes.
        case address
    }

    /// One line of the Service column.
    public struct Line: Sendable, Hashable {
        /// The line's words.
        public let sentence: Sentence

        /// What it holds.
        public let content: Content

        init(_ body: String, _ content: Content = .words) {
            sentence = Sentence(body: body)
            self.content = content
        }

        /// A line that is a whole sentence of its own, whose names stay told apart from its words.
        init(_ sentence: Sentence) {
            self.sentence = sentence
            content = .words
        }
    }

    /// Which place it is. It holds a host or an address, so it is never drawn, spoken or logged.
    public let place: LedgerPlace

    /// The group it is in.
    public let group: LedgerGroup

    /// Where it is: a service, a host, an address, "This Mac", "Not kept", "Another account on this Mac".
    public let title: Line

    /// What goes with the title: the owner, what an unrecognized place is, or another account's address. `nil` for a
    /// service whose owner is known and not given (`Destination.owner`).
    public let detail: Line?

    /// Who used it.
    public let users: DestinationUsers

    /// How much data moved.
    public let data: LedgerAmountCell

    /// When it was first seen.
    public let firstSeen: FirstSeenField

    /// What the policy did.
    public let status: VerdictWord

    /// The row of a place.
    public init(_ entry: LedgerEntry, context: SentenceContext) {
        place = entry.place
        group = LedgerGroup(entry)
        (title, detail) = entry.account == .person
            ? Self.lines(of: entry.destination, context)
            : Self.linesOfAnotherAccount(entry.destination)
        users = DestinationUsers(entry.users, context: context)
        data = LedgerAmountCell(entry, formatter: context.formatter)
        firstSeen = FirstSeenField(entry, formatter: context.formatter)
        status = VerdictWord(entry)
    }

    /// Where a place of the person's own is, in one line: what the card titles its row with.
    static func title(of destination: Destination, _ context: SentenceContext) -> Line {
        lines(of: destination, context).0
    }

    private static func lines(of destination: Destination, _ context: SentenceContext) -> (Line, Line?) {
        switch destination.naming {
        case let .service(_, name, _):
            let title = SentenceName(service: name).placed(.destination, bracketed: false)
            return (Line(title ?? RowKey.noReadableService.text()), owner(of: destination))
        case let .host(bound):
            let host = SentenceName(host: bound.host, suffixes: context.suffixes)
            // A host always has something readable: it is ASCII letters, digits, hyphens and dots.
            return (
                Line(host.placed(.destination, bracketed: false) ?? RowKey.notRecognized.text(), .host),
                Line(LedgerKey.hostNotRecognized.text())
            )
        case let .address(address, .notReported):
            return (Line(address.sentenceText, .address), Line(LedgerKey.addressNotRecognized.text()))
        case let .address(address, .notCovered):
            return (Line(address.sentenceText, .address), Line(RowKey.notNamedYet.text()))
        case let .thisMac(name, _):
            let service = name.flatMap { SentenceName(service: $0).placed(.destination, bracketed: false) }
            return (Line(RowKey.thisMac.text()), Line(service ?? LedgerKey.thisMacOnly.text()))
        case .notKept where destination == .ofWebView:
            return (Line(RowKey.notKept.text()), Line(LedgerKey.webPage.text()))
        case .notKept:
            let why = destination.isOfBrowser ? AgentsListKey.browsersNotKept.text() : LedgerKey.placeNotKept.text()
            return (Line(RowKey.notKept.text()), Line(why))
        }
    }

    /// Another account's place: its address alone, or "Not kept". The ledger gives such a place no other naming, and
    /// one that came with a site name would show none here.
    private static func linesOfAnotherAccount(_ destination: Destination) -> (Line, Line?) {
        let detail: Line? = switch destination.naming {
        case let .address(address, _): Line(address.sentenceText, .address)
        case .thisMac: Line(LedgerKey.thisMacOnly.text())
        case .notKept: Line(RowKey.notKept.text())
        case .service, .host: nil
        }
        return (Line(RowKey.anotherAccount.text()), detail)
    }

    /// The owner beside a service's name, as the knowledge base gives it; "Owner not known" when it gives none; and
    /// nothing when it is said to be known and not who it is.
    private static func owner(of destination: Destination) -> Line? {
        guard destination.ownerKnown else { return Line(LedgerKey.ownerNotKnown.text()) }
        return destination.owner
            .flatMap { SentenceName(owner: $0).placed(.destination, bracketed: false) }
            .map { Line($0) }
    }
}

extension DestinationRow: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<destination row>"
}
