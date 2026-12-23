// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions

/// Holds every end to when its session last went on, by the engine's own account and nothing of how an end is worked
/// out: a session that went on when a moment was over ended at that moment or later, never before it.
///
/// The reference model works ends out as the engine does, so a mistake in the rule both keep passes there. This does
/// not know the rule. What it lets through: an end at the very moment after which the session still went on, which is
/// too early as well, and shows here only once another moment has passed in between.
struct SessionEndWatch {
    private var wentOnAt: [SessionRoot: Date] = [:]
    /// How many ends it held to a time.
    private(set) var held = 0

    /// What is wrong with an end, or `nil`. Ask it after every event.
    mutating func check(_ engine: Engine) -> String? {
        for (root, session) in engine.sessions {
            guard let end = session.end, let last = wentOnAt.removeValue(forKey: root) else { continue }
            held += 1
            if end.foundGone < last {
                return "a session that went on ended \(last.timeIntervalSince(end.foundGone)) s before that"
            }
        }
        // Inside a moment or a run, what the engine keeps is as of the moment before.
        guard !engine.isInRun, engine.news.isEmpty, engine.released.isEmpty, let now = engine.table.latest else {
            return nil
        }
        for (root, session) in engine.sessions where !session.life.isEnded {
            wentOnAt[root] = now
        }
        return nil
    }
}
