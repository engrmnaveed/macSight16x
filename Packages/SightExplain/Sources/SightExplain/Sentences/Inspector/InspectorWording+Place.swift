// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// The facts of Where (B10): the host and how its name was learned, the address and port, who runs the service, what
/// kind it is, and when it was first seen.
extension InspectorWording {
    /// The fields of Where. Name from is there only when there is a name; Owner is not there for this Mac, and neither
    /// Owner nor Category for another account's connection, of which nothing but the address is looked up, or where the
    /// destination is not kept, whose other facts say so.
    var place: [InspectorField] {
        let destination = connection.destination
        var fields = [InspectorField(.host, host)]
        if !isAnotherAccounts, let bound = destination.boundName {
            fields.append(InspectorField(.nameFrom, .init(Self.words(for: bound.source).text())))
        }
        fields.append(InspectorField(.addressAndPort, addressAndPort))
        if !isAnotherAccounts, !isNotKept {
            if !destination.isThisMac {
                fields.append(InspectorField(.owner, owner))
            }
            fields.append(InspectorField(.category, category))
        }
        fields.append(InspectorField(.firstSeen, firstSeen))
        return fields
    }

    /// The host: only a name tied to the address. An address with none says that its name is hidden, or not available
    /// yet, and why; a name the program gave stands under it in the claim's own words, never as the host (the lead's
    /// rulings Q11 and Q12 on M2-13). A destination that is not kept says so, whosever connection it is.
    var host: InspectorField.Line {
        guard !isAnotherAccounts || isNotKept else {
            return .init(InspectorKey.notShown.text(), note: InspectorKey.notShownWhy.text(), isKnown: false)
        }
        let destination = connection.destination
        if let bound = destination.boundName {
            return .init(SentenceName(host: bound.host, suffixes: context.suffixes).destinationPhrase())
        }
        let claim = destination.claimSentence(context)
        switch destination.naming {
        case .address(_, .notReported):
            let note = claim ?? InspectorKey.nameHiddenWhy.text()
            return .init(InspectorKey.nameHidden.text(), note: note, isKnown: false)
        case .address(_, .notCovered):
            let note = claim ?? InspectorKey.namesNotCoveredWhy.text()
            return .init(RowKey.notNamedYet.text(), note: note, isKnown: false)
        case let .thisMac(name, _):
            let service = name.flatMap { SentenceName(service: $0).placed(.destination, bracketed: false) }
            return .init(RowKey.thisMac.text(), note: service)
        case .notKept:
            return .notKept
        case .service, .host:
            return .notKnown()
        }
    }

    /// The address and port as the path and the field have them: as `farEnd` writes them, else why there is none.
    var addressAndPort: InspectorField.Line {
        farEnd.map { .init($0) } ?? (isNotKept ? .notKept : .notKnown())
    }

    private static func words(for source: NameSource) -> InspectorKey {
        switch source {
        case .flow: .nameFromConnection
        case .dnsAnswer: .nameFromDNSAnswer
        case .tlsClientHello: .nameFromTLSServerName
        }
    }

    private var owner: InspectorField.Line {
        guard let owner = inspection.owner,
              let placed = SentenceName(validated: owner.text).placed(.destination, bracketed: false)
        else { return .notKnown() }
        return .init(placed)
    }

    /// Whether the destination is one Sight looked up and does not recognize. Not one of this Mac, nor one where names
    /// are not covered at all, since nothing could be recognized there; nor another account's or one that is not kept,
    /// which are not looked up.
    var isUnrecognized: Bool {
        let destination = connection.destination
        guard !isAnotherAccounts, destination.category == nil else { return false }
        return switch destination.naming {
        case .thisMac, .address(_, .notCovered), .service, .notKept: false
        case .address(_, .notReported), .host: true
        }
    }

    /// The category in the guide's words. A destination with none is unrecognized, or not known.
    private var category: InspectorField.Line {
        let destination = connection.destination
        if let category = destination.category {
            return CategoryWord(category).map { .init($0.text()) } ?? .notKnown()
        }
        if isUnrecognized {
            return .init(CategoryWord.unrecognized.text())
        }
        return switch destination.naming {
        case .thisMac: .init(ExposureKey.thisMacOnlyRow.text())
        case .notKept: .notKept
        case .address, .service, .host: .notKnown()
        }
    }

    /// When the destination was first seen, for the actor and for this Mac: one line where both say the same, else a
    /// line each. No first contact is worked out where the destination is not kept, and nothing is said of one for
    /// another account's connection (`ConnectionActivity.shownFirstContact`), a date that a source holds included:
    /// "Not known", for no one in particular.
    private var firstSeen: [InspectorField.Line] {
        guard !isNotKept else { return [.notKept] }
        guard !isAnotherAccounts else { return [.notKnown()] }
        let contact = connection.firstContact
        let forActor = firstSeen(contact.forActor, inspection.firstSightings.forActor)
        let forMac = firstSeen(contact.forMac, inspection.firstSightings.forMac)
        guard forActor != forMac else { return [line(forActor, InspectorKey.forActorAndMac.text(whose))] }
        return [
            line(forActor, InspectorKey.forActor.text(whose)),
            line(forMac, InspectorKey.forMac.text()),
        ]
    }

    /// Words for one first sighting, or `nil` when it is not known: "New today, 9:40:07 AM" for this connection's own,
    /// the day and time a source holds, or "Seen before" where no source has a date (the lead's ruling Q16 on M2-13).
    private func firstSeen(_ isFirst: Observed<Bool>, _ date: Observed<Date>) -> String? {
        if isFirst == .known(true) {
            let start = connection.firstSeen
            return words(isRecentDay(start) ? InspectorKey.newOnDay : .newOnDate, for: start, .middleOfSentence)
        }
        if case let .known(date) = date, let dated = words(WhenPhrase.dayAtTime, for: date, .standalone) {
            return dated
        }
        return isFirst == .known(false) ? RowKey.seenBefore.text() : nil
    }

    private func words(
        _ key: any WordsKey,
        for date: Date,
        _ position: FormatStyleCapitalizationContext
    ) -> String? {
        guard let clock = clock(date, seconds: true) else { return nil }
        return key.text(context.formatter.day(date, now: now, context: position), clock)
    }

    private func line(_ words: String?, _ whose: String) -> InspectorField.Line {
        words.map { .init($0, note: whose) } ?? .notKnown(note: whose)
    }

    /// Whose first sightings they are: "this agent", as a signal's sentence names the kind of actor (`NounKey`). Where
    /// a program from the agent's session made the connection, the panel's actor and its chip are that program, so the
    /// agent is named: "Claude Code".
    private var whose: String {
        let subject = connection.subject
        guard !subject.acts, let named = subject.sentenceName(context: context) else {
            return NounKey.words(for: kindOfActor)
        }
        return named.actorPhrase(atStart: false, slot: .agent)
    }
}

extension Destination {
    /// The host name tied to the address, if there is one. A name the program only claimed is never it.
    var boundName: BoundName? {
        switch naming {
        case let .service(_, _, .known(bound)), let .host(bound): bound
        case .service, .address, .thisMac, .notKept: nil
        }
    }

    /// Whether the connection stayed on this Mac, by its address alone.
    var isThisMac: Bool {
        if case .thisMac = naming {
            true
        } else {
            false
        }
    }
}
