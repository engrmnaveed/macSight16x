// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPolicy

/// What the sample actors and the sample Mac had reached, and since when: the history the policy is compiled with.
///
/// It is read from the day's records as a store keeps them, so it holds nothing of where a browser connected
/// (`../decisions.md` #98). A place counts once a connection to it was let through: the one held and kept stopped was
/// never reached. Every place of the day was reached before the day too, but for its first contacts. This Mac itself
/// and another account's connections are in no history.
struct DemoReached: Sendable {
    /// A place reached for the first time in the sample day.
    private struct First {
        let time: Date
        let actor: ActorRef?
        let place: DemoPlace
    }

    /// The places each actor had reached before the day, for those whose connections can be scored.
    private var byActor: [ActorRef: Set<DemoPlace>] = [:]
    /// The places any actor had reached before the day.
    private var onThisMac: Set<DemoPlace> = []
    private var firsts: [First] = []

    /// Reads the day's records. `owners` names the actors a policy can, the agents, the bot and macOS, and `earlier`
    /// gives the places each had reached before the day and not on it.
    init(records: [ConnectionActivity], owners: [ActorID: ActorRef], earlier: [ActorRef: [DemoPlace]]) {
        for (owner, places) in earlier {
            for place in places {
                add(place, of: owner)
            }
        }
        for record in records where record.subject.account == .person && Self.wasLetThrough(record) {
            guard let place = DemoPlace(record) else { continue }
            let owner = owners[record.subject.id]
            if record.firstContact.forActor == .known(true) {
                firsts.append(First(time: record.firstSeen, actor: owner, place: place))
            } else {
                add(place, of: owner)
            }
        }
    }

    private static func wasLetThrough(_ record: ConnectionActivity) -> Bool {
        switch record.verdict {
        case .pass, .note: true
        case .hold, .stop, nil: false
        }
    }

    private mutating func add(_ place: DemoPlace, of actor: ActorRef?) {
        onThisMac.insert(place)
        if let actor {
            byActor[actor, default: []].insert(place)
        }
    }

    /// The places an actor had reached before a moment.
    func places(of actor: ActorRef, before moment: Date) -> Set<DemoPlace> {
        (byActor[actor] ?? []).union(firsts.filter { $0.actor == actor && $0.time < moment }.map(\.place))
    }

    /// The history a connection that starts at `moment` is judged with.
    func history(before moment: Date, usualUpload: [ActorRef: UInt64]) -> DestinationHistory {
        let actors = Set(byActor.keys).union(firsts.filter { $0.time < moment }.compactMap(\.actor))
        let here = onThisMac.union(firsts.filter { $0.time < moment }.map(\.place))
        return DestinationHistory(
            byActor: Dictionary(uniqueKeysWithValues: actors.map { actor in
                (actor, Set(places(of: actor, before: moment).map(\.key)))
            }),
            onThisMac: Set(here.map(\.key)),
            usualUpload: usualUpload
        )
    }
}
