// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Where in the stream a new registry file comes, over the same seeded streams as the reference test: every change that
/// came inside a moment is moved to the moment's end, or before the moment once the moment before it is settled, and
/// the engine must give the same sessions and answers (actors-and-agents §4, "Order").
@Suite("Session engine: where a new registry file comes")
struct SessionEngineFilePlaceTests {
    /// Where a change that came inside a moment is moved to.
    enum Place {
        /// Before the moment's first event, once the moment before is settled.
        case beforeTheMoment
        /// After the moment's last event, before it is settled.
        case atTheMomentsEnd
    }

    /// The engine after a stream whose changes inside a moment were moved, and how many were.
    static func moving(_ history: SessionStreamHistory, to place: Place) -> (engine: Engine, moved: Int) {
        let events = history.events
        var early: [Int: [AgentMatcher]] = [:]
        var late: [Int: [AgentMatcher]] = [:]
        var moved: Set<Int> = []
        let markers = history.secondOpeningMarkers
        for moment in Self.moments(of: history) {
            // A second opening is read at the first event after it, under the file of that time. A file that came
            // before that event would read the opening too, which is another stream.
            if place == .beforeTheMoment, markers.contains(moment.lowerBound - 1) {
                continue
            }
            for index in moment where index != moment.upperBound - 1 {
                guard let change = history.registryChanges[index] else { continue }
                moved.insert(index)
                if place == .beforeTheMoment {
                    early[moment.lowerBound, default: []].append(change)
                } else {
                    late[moment.upperBound - 1, default: []].append(change)
                }
            }
        }
        var engine = Engine.fixture(limits: history.limits, opened: false)
        for (index, event) in events.enumerated() {
            if let changes = early[index] {
                // Once the moment before is settled. When a change already waits for this moment, as one after a gap
                // or after the owner settled, that moment is settled already: settling again would resolve what waits
                // on its own, as an owner may, which is not the same stream.
                if !engine.restatesAwaitNextMoment {
                    engine.settle()
                }
                changes.forEach { engine.replaceRecognizer($0) }
            }
            engine.apply(event)
            // Moved to the moment's end, they still come before what the owner does after its last event: a change
            // there, and a settle, which comes only at a moment's end.
            late[index]?.forEach { engine.replaceRecognizer($0) }
            engine.take(history.ownerSteps(after: index).filter { step in
                if case .change = step {
                    return !moved.contains(index)
                }
                return true
            })
        }
        engine.settle()
        return (engine, moved.count)
    }

    /// The ranges of event indices that share one moment, after the opening's marker. A gap has no moment and is a
    /// moment of its own: it settles what came before it, so a change is never moved across one, nor from one stream to
    /// the next.
    static func moments(of history: SessionStreamHistory) -> [Range<Int>] {
        let events = history.events
        let opening = events.firstIndex(of: .resynchronized) ?? events.count
        var moments: [Range<Int>] = []
        var first = opening + 1
        for index in events.indices.dropFirst(opening + 1) where index > first {
            let moment = SessionStreamHistory.moment(of: events[index])
            let before = SessionStreamHistory.moment(of: events[index - 1])
            if moment == nil || before == nil || moment != before || history.streamEnds.contains(index - 1) {
                moments.append(first ..< index)
                first = index
            }
        }
        if first < events.count {
            moments.append(first ..< events.count)
        }
        return moments
    }

    @Test(arguments: [Place.atTheMomentsEnd, .beforeTheMoment])
    func `a new file inside a moment gives the same sessions and answers as one at its end or before it`(
        place: Place
    ) async {
        var differences: [String] = []
        var moved = 0
        for history in SessionEnginePropertyTests.histories {
            await Task.yield()
            let inside = SessionEnginePropertyTests.final(history.events, history)
            let elsewhere = Self.moving(history, to: place)
            moved += elsewhere.moved
            if inside.sessions != elsewhere.engine.sessions {
                differences.append("seed \(history.seed): the sessions differ")
            } else if inside.tracked.mapValues(\.answer) != elsewhere.engine.tracked.mapValues(\.answer) {
                differences.append("seed \(history.seed): the answers differ")
            } else if inside.doubts != elsewhere.engine.doubts {
                differences.append("seed \(history.seed): the answers differ in whether they may have lost a session")
            } else if inside.memory.entries != elsewhere.engine.memory.entries {
                differences.append("seed \(history.seed): the memories differ")
            }
        }
        #expect(differences.isEmpty, "\(differences.prefix(5))")
        // About one stream in five has a change inside a moment, before another event of it (65 changes in the 300
        // default streams). The floor was a quarter before the streams fell behind: a change that comes before the
        // subscriber falls behind is at its moment's end, since the gap ends that moment, and no change comes right
        // after a resync's marker, so fewer changes are left inside a moment to move.
        #expect(moved >= SessionEnginePropertyTests.histories.count / 6, "\(moved) changes inside a moment")
    }
}
