// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A day's places turned round: each of the person's programs once, with everything it was connected to (NET-4; the
/// lead's ruling R1 on M2-13). It is the same connections as the day's entries, and adds nothing to them.
///
/// It is how a day of addresses alone is shown (`LedgerCoverage.hasNoNames`). There an address says little of a place,
/// and which program had the connection is the one thing Sight is sure of.
///
/// - **This Mac's own ports** are in no program's places: every program that used one is in `thisMacOnly`, and one that
///   was connected to nothing else is there alone.
/// - **A browser's places are never here** (`../decisions.md` #98), even where the day has some from before Sight knew
///   that the program is a browser: its row has none, and it is not in `thisMacOnly`. The store clears those too, and
///   nothing here waits for it.
/// - **Another account's connections** are not here, since no program of another account is named (`../decisions.md`
///   #62 a). The lines under the list count their places (`LedgerDay.placesNotListed(byProgram:context:)`).
/// - **What the day does not list** cannot be told by program. `mayMissPrograms` says that some may be missing.
public struct LedgerByProgram: Sendable, Equatable {
    /// Every program with a connection off this Mac, in the order of the list: the agents and the bots, those that may
    /// be agents, the apps with an agent inside, then the rest, within each the one with the most places first
    /// (`LedgerProgram`).
    public let programs: [LedgerProgram]

    /// Every program but a browser that was connected to a port of this Mac, or by one of its own, as the users of one
    /// place, or `nil` when none was. They are in the order of the list, so that an agent is named first in a row that
    /// names two of many. None is said to be left out: a program not named at one port may be named at another, so
    /// `mayMissPrograms` speaks of these too.
    public let thisMacOnly: LedgerUsers?

    /// Whether programs may have connected that are not here: the day names no more than so many a place, and lists no
    /// more than so many places.
    public let mayMissPrograms: Bool

    /// Turns a day round. `agentsInside` says which apps agents run inside now, which moves those apps up and counts
    /// nothing anew.
    public init(_ day: LedgerDay, agentsInside: AgentsInside = .none) {
        var reached: [LedgerProgram.Key: [Reached]] = [:]
        var local: [LedgerProgram.Key: [Reached]] = [:]
        let entries = day.entries.filter { $0.account == .person }
        let browsers = day.browsers
        for entry in entries {
            for user in entry.users.named {
                let key = LedgerProgram.Key(user.subject)
                if entry.place.isThisMac {
                    guard !browsers.contains(key) else { continue }
                    local[key, default: []].append(Reached(entry: entry, user: user))
                } else {
                    reached[key, default: []].append(Reached(entry: entry, user: user))
                }
            }
        }
        let rest = day.rest.filter { $0.account == .person }
        let notAllNamed = entries.filter { $0.users.leftOut > 0 }.map(\.place)
        mayMissPrograms = !rest.isEmpty || !notAllNamed.isEmpty
        programs = Self.programs(
            reached,
            mayHaveMorePlaces: rest.contains { $0.places.number > $0.thisMacPorts }
                || notAllNamed.contains { !$0.isThisMac && !$0.isNotKept },
            agentsInside
        )
        let users = Self.programs(local, mayHaveMorePlaces: false, agentsInside).map(\.user)
        thisMacOnly = users.isEmpty ? nil : LedgerUsers(named: users, leftOut: 0)
    }

    /// Each program with the places given for it, in the order of the list.
    private static func programs(
        _ reached: [LedgerProgram.Key: [Reached]],
        mayHaveMorePlaces: Bool,
        _ inside: AgentsInside
    ) -> [LedgerProgram] {
        reached
            .compactMap {
                LedgerProgram($0.key, reached: $0.value, mayHaveMorePlaces: mayHaveMorePlaces, agentsInside: inside)
            }
            .sorted { $0.comesBefore($1) }
    }
}

extension LedgerDay {
    /// The person's programs Sight knows to be browsers: each has a connection that is known as a browser's, whatever
    /// else was seen of it. One that the browsers' place does not name (`LedgerUsers`) is not among them, and neither
    /// is an agent with a session Sight treats as a browser: its other sessions are not, and keep their places.
    var browsers: Set<LedgerProgram.Key> {
        let places = entries.filter { $0.account == .person && $0.place.site == .browsers }
        let programs = places.flatMap(\.users.named).map(\.subject).filter { $0.session == nil }
        return Set(programs.map { LedgerProgram.Key($0) })
    }
}

extension LedgerEntry {
    /// Whether every program the place names is one of these `browsers`, so that no other is known to have used it.
    func isUsed(onlyBy browsers: Set<LedgerProgram.Key>) -> Bool {
        !users.named.isEmpty && users.named.allSatisfy { browsers.contains(LedgerProgram.Key($0.subject)) }
    }
}

/// A place and one of its users.
private struct Reached {
    let entry: LedgerEntry
    let user: LedgerUser
}

private extension [Reached] {
    /// In the order the user was first seen at the places, and by place where that is one moment.
    var inOrder: [Reached] {
        map { (reached: $0, order: LedgerOrder($0.entry.place)) }
            .sorted { ($0.reached.user.firstSeen, $0.order) < ($1.reached.user.firstSeen, $1.order) }
            .map(\.reached)
    }
}

private extension LedgerProgram {
    init?(_ key: Key, reached: [Reached], mayHaveMorePlaces: Bool, agentsInside: AgentsInside) {
        let inOrder = reached.inOrder
        guard let user = LedgerUser(ofPlaces: inOrder.map(\.user)) else { return nil }
        self.key = key
        self.user = user
        inside = agentsInside.mark(of: user.subject)
        self.mayHaveMorePlaces = mayHaveMorePlaces
        func connections(_ site: LedgerPlace.Site) -> Int {
            inOrder.reduce(0) { $0 + ($1.entry.place.site == site ? $1.user.connections : 0) }
        }
        ofBrowser = connections(.browsers)
        ofWebView = connections(.webView)
        notKept = connections(.notKept)
        let isBrowser = ofBrowser > 0 && user.subject.session == nil
        let kept = isBrowser ? [] : inOrder.filter { !$0.entry.place.isNotKept }
        places = kept.map { Place($0.entry, reachedBy: $0.user) }.sorted { $0.comesBefore($1) }
    }
}

extension LedgerByProgram: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger by program>"
}
