// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// One program of a day shown by program, in words: its name, how many addresses it was connected to and the newest of
/// them, and when it was last seen connected (the lead's ruling R1 on M2-13; no frame draws it).
///
/// - **One address** stands alone, up to `places` of them under their count, and of more the first two, the count and
///   how many more there are. The row then opens in place, to `placesOpened` at most.
/// - **A place Sight does not keep** has no address, so a browser's row reads "Not kept" with why, whatever was seen of
///   it before Sight knew what it is (`../decisions.md` #98), and any other program's is said beside its addresses. So
///   is that of an agent's session Sight treats as a browser, which it could keep and does not.
/// - **A count** says "at least" where the day does not name every program of a place or list every place. That short
///   connections can be missed is said once on the page, for every count on it.
/// - **An app with an agent of its own** says that its places may be the agent's too, and never which of them are
///   (`AgentsInside`).
/// - **"Now"** is said only while the day is read up to now: where the connections were read less far, which the page
///   says, the row gives the time.
///
/// It decides no color and no layout, and every word is made here once.
public struct ProgramRow: Sendable, Equatable {
    /// The most places a row shows whole before it is opened.
    public static let places = 3

    /// The most places a row shows once it is opened: a list has a limit until it can be searched (X5).
    public static let placesOpened = 100

    /// Which program it is. It is never drawn, spoken or logged.
    public let program: LedgerProgram.Key

    /// What its name calls it, which picks its mark (`Subject.shownKind`).
    public let kind: Subject.Kind

    /// Its name, as it stands alone.
    public let name: Sentence

    /// Whether it is an app with the mark "Agent inside" (`AgentsInside`).
    public let hasAgentInside: Bool

    /// "38 addresses", or "Not kept" for a program whose places are none of them kept, and `nil` for one address.
    public let title: Sentence?

    /// The places it names, up to `placesOpened`, in the order of the list.
    public let lines: [Line]

    /// How many of `lines` show while the row is closed. All of them where it has nothing to open.
    public let linesWhenClosed: Int

    /// "36 more addresses": what the row does not show while it is closed, or `nil` where it has nothing to open.
    public let moreWhenClosed: Sentence?

    /// "2,900 more addresses": what it does not show even when it is opened, or `nil` where it shows every place.
    public let moreWhenOpened: Sentence?

    /// What is said of its places, a line each: of those that are not kept, and that an app's own agent may have
    /// reached some.
    public let notes: [Sentence]

    /// "Now", while a connection is open, else when one was last seen: "9:31 AM".
    public let lastSeen: String

    /// The row of a program of a day.
    public init(_ program: LedgerProgram, of day: LedgerDay, context: SentenceContext) {
        let places = program.places
        let isShort = places.count <= Self.places
        let formatter = context.formatter
        let subject = program.user.subject
        self.program = program.key
        kind = subject.shownKind
        name = Sentence(body: subject.actorPhrase(atStart: true, tool: nil, context: context))
        title = Self.title(program, formatter).map { Sentence(body: $0) }
        lines = places.prefix(Self.placesOpened).map { Line($0.destination, context) }
        linesWhenClosed = isShort ? places.count : Self.places - 1
        moreWhenClosed = isShort ? nil : Self.more(places.dropFirst(Self.places - 1), formatter)
        moreWhenOpened = Self.more(places.dropFirst(Self.placesOpened), formatter)
        hasAgentInside = program.inside != nil
        notes = Self.notes(program, context).map { Sentence(body: $0) }
            + (program.inside?.hasOwn == true ? [.mayIncludeOwnAgent(of: subject, context: context)] : [])
        lastSeen = program.user.lastSeenText(of: day, formatter)
    }

    /// How many places there are, or that none is kept.
    private static func title(_ program: LedgerProgram, _ formatter: SightFormatter) -> String? {
        let places = program.places
        guard !places.isEmpty else { return RowKey.notKept.text() }
        guard places.count > 1 || program.mayHaveMorePlaces else { return nil }
        let key: AgentRowKey = places.allSatisfy(\.isAddressAlone)
            ? Plural.key(for: places.count, one: .address, other: .addresses)
            : Plural.key(for: places.count, one: .service, other: .services)
        let count = key.text(formatter.count(places.count))
        return program.mayHaveMorePlaces ? RowKey.atLeast.text(count) : count
    }

    /// How many places a row leaves out, or `nil` when it leaves out none.
    private static func more(_ places: ArraySlice<LedgerProgram.Place>, _ formatter: SightFormatter) -> Sentence? {
        guard !places.isEmpty else { return nil }
        let key: LedgerFoldKey = places.allSatisfy(\.isAddressAlone)
            ? Plural.key(for: places.count, one: .moreAddress, other: .moreAddresses)
            : Plural.key(for: places.count, one: .moreService, other: .moreServices)
        return Sentence(body: key.text(formatter.count(places.count)))
    }

    /// Why some of its places are not here. How many connections went to them is said beside other places, where "this"
    /// would say nothing.
    private static func notes(_ program: LedgerProgram, _ context: SentenceContext) -> [String] {
        let formatter = context.formatter
        var notes = browsersNote(program, context).map { [$0] } ?? []
        if program.ofWebView > 0 {
            notes.append(LedgerKey.webPage.text())
        }
        guard program.notKept > 0 else { return notes }
        guard !program.places.isEmpty || program.ofBrowser > 0 else { return notes + [LedgerKey.placeNotKept.text()] }
        let key = Plural.key(for: program.notKept, one: SessionKey.placeNotKept, other: .placesNotKept)
        return notes + [key.text(formatter.count(program.notKept))]
    }

    /// That Sight keeps no place of a browser, or `nil` for a program with no connection of one. An agent is never
    /// called one: Sight treats a session of its as a browser. Beside the places of its other sessions the note says of
    /// how many connections that goes.
    private static func browsersNote(_ program: LedgerProgram, _ context: SentenceContext) -> String? {
        let (count, agent) = (program.ofBrowser, program.user.subject)
        guard count > 0 else { return nil }
        guard agent.session != nil else { return AgentsListKey.browsersNotKept.text() }
        guard !program.places.isEmpty else { return Sentence.treatedAsBrowser(agent, context: context).text }
        let key: UnkeptPlacesKey = Plural.key(
            for: count, one: .connectionTreatedAsBrowsers, other: .connectionsTreatedAsBrowsers
        )
        return key.text(context.formatter.count(count))
    }
}

public extension ProgramRow {
    /// One place of a program: where it is, and of an address what its number alone says of it.
    struct Line: Sendable, Hashable {
        /// The address, or the host or the service it is.
        public let place: DestinationRow.Line

        /// "On a local network" or "On a private network" for an address of one (`InternetAddress.localNetwork`), and
        /// `nil` for any other place. Whose network it is, and what is there, the number cannot say.
        public let network: Sentence?

        init(_ destination: Destination, _ context: SentenceContext) {
            place = DestinationRow.title(of: destination, context)
            network = Self.network(of: destination).map { Sentence(body: $0) }
        }

        private static func network(of destination: Destination) -> String? {
            guard case let .address(address, _) = destination.naming else { return nil }
            return switch address.localNetwork {
            case .linkLocal: LedgerKey.onLocalNetwork.text()
            case .privateUse: LedgerKey.onPrivateNetwork.text()
            case nil: nil
            }
        }
    }
}

/// The row of what never left this Mac, on a day shown by program: "This Mac only", and every program that was
/// connected to another on this Mac, at either end of the connection. The ports are not told at 1×.
public struct ThisMacRow: Sendable, Equatable {
    /// "This Mac only".
    public let title: Sentence

    /// Which programs they are.
    public let users: DestinationUsers

    /// "Connected to a program on this Mac: Claude Code, Mail, and 3 more.": the row for a person who hears it. Its
    /// names stand where every other row has addresses, and only a sentence says that they are not.
    public let sentence: Sentence

    /// "Now", while a connection is open, else when one was last seen.
    public let lastSeen: String

    /// The row of a day, or `nil` when no program connected to this Mac.
    public init?(_ programs: LedgerByProgram, of day: LedgerDay, context: SentenceContext) {
        guard let users = programs.thisMacOnly, let all = LedgerUser(ofPlaces: users.named) else { return nil }
        title = Sentence(body: ExposureKey.thisMacOnlyRow.text())
        self.users = DestinationUsers(users, context: context)
        sentence = Sentence(body: LedgerKey.usersOfThisMac.text(DestinationUsers.line(users, context)))
        lastSeen = all.lastSeenText(of: day, context.formatter)
    }
}

private extension LedgerUser {
    /// "Now" for a user with a connection open now, on a day read up to now, else the time it was last seen.
    func lastSeenText(of day: LedgerDay, _ formatter: SightFormatter) -> String {
        isOpenNow && !day.coverage.isBehind ? LedgerKey.now.text() : formatter.clockTime(lastSeen)
    }
}

private extension LedgerProgram.Place {
    /// Whether it is an address with no name tied to it, which no sentence calls a service.
    var isAddressAlone: Bool {
        if case .address = destination.naming {
            true
        } else {
            false
        }
    }
}

extension ProgramRow.Line: PlaceholderPrinting {
    /// A fixed placeholder. The host and the address are never printed.
    public static let placeholder = "<program place>"
}

extension ProgramRow: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<program row>"
}

extension ThisMacRow: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<this Mac row>"
}
