// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension NetworkRow {
    /// The card's row of one of the day's places (B9; views.md §15.4), from its words. Every word is `SightExplain`'s
    /// and is taken whole: nothing here words, counts or leaves out anything of its own.
    ///
    /// Made where it is worded, off the main actor, once for as long as its place says the same.
    init(_ row: DestinationRow, id: Identity) {
        let title = Content(row.title.content)
        let detail = row.detail.map { Content($0.content) } ?? .words
        self.init(
            id: id,
            group: NetworkGroup(row.group),
            form: Form(row.group),
            title: Self.cell(row.title, style: title == .words ? .body : .data),
            titleContent: title,
            detail: row.detail.map { Self.cell($0, style: detail == .words ? .body : .dataSmall) },
            detailContent: detail,
            users: Users(row.users),
            data: NetworkAmount(row.data),
            firstSeen: row.firstSeen.text,
            status: NetworkStatus(row.status),
            statusText: row.status.text
        )
    }

    /// A line that says where a place is, with no name in it set apart: B9 sets a service, a host and an address in the
    /// line's own type and weight. A sentence needs its names set apart from Sight's words, and here a line is all the
    /// one or all the other. A session's page draws the same places, so its rows are made with it too.
    static func cell(_ line: DestinationRow.Line, style: ActivityCellText.Style) -> ActivityCellText {
        ActivityCellText(
            text: line.sentence.reading(.styled).text,
            names: [],
            spoken: line.sentence.reading(.plain).text,
            style: style
        )
    }
}

extension NetworkRow.Form {
    /// A service Sight recognizes and this Mac are a name with what follows it on one line; a host, an address and what
    /// is not kept are a title over a second line (B9).
    init(_ group: LedgerGroup) {
        switch group {
        case .modelProviders, .codeHosting, .packageRegistries, .documentation, .messaging, .analytics,
             .contentDelivery, .otherServices, .thisMac:
            self = .service
        case .browsers, .notKept, .unrecognized:
            self = .place
        }
    }
}

extension NetworkRow.Content {
    /// What a line of the Service column holds.
    init(_ content: DestinationRow.Content) {
        switch content {
        case .words: self = .words
        case .host: self = .host
        case .address: self = .address
        }
    }
}

extension NetworkRow.Users {
    /// The marks of the users the ledger lists, and all of them in one line for VoiceOver.
    ///
    /// Of users it does not list the ledger counts the connections, so how many they are is not known, only that there
    /// is one at least. Another account's programs are not named, and nothing is counted of them here either.
    init(_ users: DestinationUsers) {
        let hasMore = users.hasOthers && !users.named.isEmpty
        self.init(
            actors: users.named.map { ActivityLine.Actor($0.kind) },
            more: hasMore ? 1 : 0,
            isAtLeast: hasMore,
            spoken: users.text.reading(.plain).text
        )
    }
}

extension NetworkGroup {
    /// The group a place's row is in, with its name.
    init(_ group: LedgerGroup) {
        self.init(kind: Kind(group), title: group.title)
    }
}

extension NetworkGroup.Kind {
    /// One to one. The guide's "Your own services" has no group in the ledger yet, since no destination says that it is
    /// one of the person's own.
    init(_ group: LedgerGroup) { // swiftlint:disable:this cyclomatic_complexity
        switch group {
        case .modelProviders: self = .modelProviders
        case .codeHosting: self = .codeHosting
        case .packageRegistries: self = .packageRegistries
        case .documentation: self = .documentation
        case .messaging: self = .messaging
        case .analytics: self = .analytics
        case .contentDelivery: self = .contentDelivery
        case .otherServices: self = .otherServices
        case .thisMac: self = .thisMac
        case .browsers: self = .browsers
        case .notKept: self = .notKept
        case .unrecognized: self = .unrecognized
        }
    }
}

extension NetworkAmount {
    /// The Data today cell: its words and what they say of the amount.
    init(_ cell: LedgerAmountCell) {
        self.init(kind: Kind(cell.kind), text: cell.text)
    }
}

extension NetworkAmount.Kind {
    /// One to one.
    init(_ kind: LedgerAmountCell.Kind) {
        switch kind {
        case .exact: self = .exact
        case .atLeast: self = .atLeast
        case .notKnown: self = .notKnown
        case .nothingSent: self = .nothingSent
        }
    }
}

extension NetworkStatus {
    /// The look of a verdict's word, which is given beside it. A connection held and then answered in a way Sight does
    /// not know is drawn as held, and its word says so. No place has the timeline's word for an event that is no
    /// connection; it would be drawn as a place with nothing decided.
    init(_ word: VerdictWord) {
        switch word {
        case .inScope: self = .inScope
        case .allowed: self = .allowed
        case .new: self = .new
        case .noted: self = .noted
        case .held, .heldAnswerNotKnown: self = .held
        case .stopped: self = .stopped
        case .stoppedByYou: self = .stoppedByYou
        case .notDecided, .notAConnection: self = .seenOnly
        }
    }
}
