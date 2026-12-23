// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// The sample day's hold queue and review queue as they stood at one moment (`DemoReview`).
struct DemoReviewStage {
    /// Something the queues are given.
    enum Event {
        /// A flow that was noted or stopped as it was decided, and the item it leaves.
        case decided(HeldFlow, Verdict, ReviewItemID)
        /// A flow that was held.
        case held(HeldFlow, HoldID)
        /// The person kept a hold stopped, and the item it leaves.
        case keptStopped(HoldID, ReviewItemID)
    }

    private(set) var holds: HoldQueue
    private(set) var review = ReviewQueue()

    /// Two empty queues, with the app there to ask the person and its prompt in sight.
    init(settings: PolicySettings) {
        holds = HoldQueue(settings: settings, sight: .inSight)
    }

    /// Gives the queues one thing that happened. A sample flow that leaves nothing in either, or an answer the hold
    /// did not take, is a broken table.
    mutating func take(_ event: Timed<Event>) throws(DemoPolicyRefusal) {
        switch event.event {
        case let .decided(flow, verdict, id):
            guard let item = ReviewItem(id: id, flow, decided: verdict) else { throw .incompleteRecord }
            _ = review.add(item)
        case let .held(flow, id):
            guard case .waits = holds.hold(flow, newHold: id).outcome else { throw .incompleteRecord }
        case let .keptStopped(hold, id):
            guard let prompt = holds.prompt, prompt.hold == hold else { throw .incompleteRecord }
            // Keep stopped leaves nothing waiting, so no other hold takes an identifier.
            let answer = HoldResolution(prompt, answer: .keepStopped)
            let reply = holds.resolve(answer, at: DemoReview.moment(event.time), newHold: hold)
            guard reply.result == .taken, reply.ends.count == 1 else { throw .incompleteRecord }
            for end in reply.ends {
                _ = review.add(ReviewItem(id: id, end))
            }
        }
    }
}
