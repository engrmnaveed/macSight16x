// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// What the document still promises of a stream once a program read late has come to a case in which it says that an
/// answer is not exact (actors-and-agents §4, "What still holds where an answer is not exact").
///
/// Which session an answer there names is then open, and with it much of what follows, so the reference's own answers
/// are no measure any more. What holds to the stream's end is:
/// - an answer changes only by news of its process, by a change of file, or when a program it was asked about under is
///   read;
/// - a session counts the running members that the answers name, and those of them that run its agent;
/// - an answer of no session given since says that a session may have been missed, if the memory had let go of one.
struct WeakerForm {
    /// The cases, each by the sentence that states it.
    enum Case: String {
        /// "Where the memory had let go of a process." A memory with room for every process, as the app's has, never
        /// comes to it.
        case letGo = "read late, past one the memory had let go of"
        /// "Where the memory keeps nothing" for a process whose walk was cut short.
        case cutShort = "read late, past one whose own answer the walk could not see"
        /// The fourth of the "Stated limits of the correction".
        case betweenMoments = "read late, two programs with more moments between than are noted"
    }

    /// Those the stream has come to, which lasts for good.
    private(set) var reached: Set<Case> = []
    /// The processes whose answers this event may have changed: those with news, and all below a program it read.
    var mayChange: Set<ProcessKey> = []
    /// What the engine's answers named after the event before.
    var named: [ProcessKey: SessionRoot?] = [:]

    var isReached: Bool {
        !reached.isEmpty
    }

    mutating func reach(_ found: Case) {
        reached.insert(found)
    }
}

extension SessionReferenceModel {
    /// Notes that a program was read above every process that was asked about under it, or under one of those, since
    /// the process at the top began to run it. One that a walk only went past was not asked about.
    mutating func noteRead(_ top: ProcessKey, since began: Int) {
        var below: Set<ProcessKey> = [top]
        for walk in past.walks where walk.moment >= began {
            if let asked = walk.keys.first, walk.keys.contains(where: below.contains) {
                below.insert(asked)
            }
        }
        weaker.mayChange.formUnion(below)
    }

    /// From here on, no more is promised than `problemInWeakerForm` holds the engine to.
    mutating func goOnWeaker(_ found: WeakerForm.Case) {
        weaker.reach(found)
        doubt.met.insert(found.rawValue)
    }

    /// Holds the engine to what the document still promises, or, in a stream that has come to none of the cases, only
    /// notes the engine's answers for the event that may.
    mutating func problemInWeakerForm(_ engine: Engine) -> String? {
        let before = weaker.named, mayChange = weaker.mayChange
        weaker.mayChange = []
        weaker.named = engine.tracked.mapValues(\.answer.session)
        guard weaker.isReached else { return nil }
        for (key, held) in engine.tracked where before[key] != .some(held.answer.session) {
            if before[key] != nil, !mayChange.contains(key) {
                return "an answer changed with no news of it, and no program read above it"
            }
            if weaker.reached.contains(.letGo), held.answer.session == nil, !held.mayHaveLostSession {
                return "an answer of no session does not say that one may have been missed"
            }
        }
        return engine.isInRun ? nil : engine.sessions.values.reduce(nil) { $0 ?? miscounted($1, in: engine) }
    }

    /// How the running members a session counts differ from those the answers name, or `nil`. News of the moment under
    /// way is in the table and in no count yet, so a session with such a member waits for the moment's end.
    private func miscounted(_ session: AgentSession, in engine: Engine) -> String? {
        let named = engine.tracked.filter { $1.answer.session == session.root && $0 != session.root.process }
        guard !named.keys.contains(where: { engine.news[$0] != nil }) else { return nil }
        let members = named.filter { engine.table.isRunning($0.key) }
        let running = members.keys.count { key in
            guard let record = engine.table.process(key), let match = engine.recognizer.sessionRoot(record) else {
                return false
            }
            return match.agent == session.root.agent
        }
        let isRight = session.counts.membersRunning == members.count && session.counts.agentMembersRunning == running
        return isRight ? nil : "a session does not count the running members that the answers name"
    }
}
