// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

extension SessionStreamHistory {
    /// Why the owner was not observing between two streams, as the service says it: the provider ended the stream.
    static let endReason = GapReason.sourceFailed

    /// What a stream with second openings reaches, for the counts of the tests that run them.
    static let secondOpeningCases = [
        "a second opening", "a resync cut off by the end of its stream", "a source failed again before it was read",
        "a provider gap came first after a second opening", "the new subscriber fell behind first of all",
        "a process event came first after a second opening",
    ]

    /// Each hard case that a share of the streams must reach.
    static let hardCases = [
        "pid reused", "parent exits before its children", "names an exited parent", "names a parent past its time",
        "child runs its parent's program", "an agent runs another in its place", "changed folder",
        "registry changed", "registry changed inside a moment", "a gap",
        "the owner settled while the stream was quiet",
        "a resync", "a resync voided by falling behind again", "a resync left out an exit",
        "a change waited for the next moment", "a change waited after a gap", "33-deep chain", "an end timed",
        "a session ended", "a member outlived its session", "a session dropped", "memory dropped a process",
        "an answer in doubt", "a chain possibly incomplete", "an agent process in a session of its own",
        "an agent process in a session inside one the engine never kept",
        "after a change, a chain reads complete", "after a change, a chain keeps the change's doubt alone",
        "after a change, an answer of no session not in doubt", "a session kept at a change",
        "after a change, a walk met the change's very microsecond", "a start shares the latest start's microsecond",
        "a start reads earlier than the latest", "a change put a kept answer's chain in doubt",
        "a change put a kept answer of no session in doubt", "a kept answer of no session left its doubt",
        "a kept answer of no session stayed in doubt", "after a change, no session known below one read before it",
        "after a change, a process above left an agent of the file in use", "a session outlived its host",
    ] + secondOpeningCases + ownerCases

    /// One stream of the contract, for the audit: from an opening to where the provider ended it, or to the end.
    struct Stream {
        var name: String
        var events: [ProcessEvent]
        /// Whether it must have ended every run it began: not one that its provider cut off.
        var isWhole: Bool
    }

    /// Every stream the history holds: each the subscriber was given, and the world without falling behind.
    var streams: [Stream] {
        var streams: [Stream] = []
        var first = 0
        for end in streamEnds.sorted() {
            streams.append(Stream(name: "given, ended", events: Array(events[first ... end]), isWhole: false))
            first = end + 1
        }
        streams.append(Stream(name: "given", events: Array(events[first...]), isWhole: true))
        return streams + [Stream(name: "without falling behind", events: world.events, isWhole: true)]
    }

    /// The index of each second opening's marker in `events`.
    var secondOpeningMarkers: Set<Int> {
        Set(streamEnds.compactMap { end in
            events[(end + 1)...].firstIndex { $0 == .resynchronized }
        })
    }

    /// The provider's stream ends, now and then part-way through a resync, and the owner subscribes again. What the
    /// world does until the new stream is lost, over any number of moments. The new stream restates every process
    /// running, each with its own last sighting, as a provider with exact times does; now and then the source fails
    /// again before the engine can read it, its opening cut off or whole. Then comes the new stream's first event: a
    /// gap of the provider's own, the new subscriber falling behind, or a process event.
    mutating func reopen() {
        if random.chance(30) {
            cutResync()
        }
        endStream()
        while random.chance(20) {
            let opening = opening()
            events += opening.prefix(1 + random.below(opening.count))
            endStream()
            cases.insert("a source failed again before it was read")
        }
        events += opening()
        deliveredLatest = running.compactMap { world.records[$0]?.lastSeen }.max() ?? world.time
        cases.insert("a second opening")
        let roll = random.below(100)
        if roll < 30 {
            gap()
            cases.insert("a provider gap came first after a second opening")
        } else if roll < 45 {
            fallBehind()
            cases.insert("the new subscriber fell behind first of all")
        } else {
            world.tick(Double(1 + random.below(30)) / 10)
            start()
            cases.insert("a process event came first after a second opening")
        }
    }

    /// The new stream's opening: every process running, in the order the world started them, and the marker.
    private func opening() -> [ProcessEvent] {
        resync(held: [], leavingOut: []) + [.resynchronized]
    }

    /// The stream ends after the latest event given, and the world goes on unseen.
    private mutating func endStream() {
        streamEnds.insert(events.count - 1)
        loseSteps()
    }

    /// The subscriber falls behind, and the stream ends before the resync's marker.
    private mutating func cutResync() {
        guard let given = deliveredLatest else { return }
        let held = Set(running)
        loseSteps()
        guard let gap = ObservationGap(from: given, to: world.time, reason: .subscriberFellBehind) else { return }
        let whole = resync(held: held, leavingOut: [])
        events.append(.gap(gap))
        events += whole.prefix(random.below(whole.count + 1))
        cases.insert("a resync cut off by the end of its stream")
    }

    /// What the world does while the subscriber is given nothing.
    private mutating func loseSteps() {
        for _ in 0 ... random.below(6) {
            if random.chance(60) {
                world.tick(Double(1 + random.below(40)) / 10)
            }
            let roll = random.below(100)
            if roll < 40 || running.isEmpty {
                start()
            } else if roll < 60 {
                exec(running[random.below(running.count)])
            } else if roll < 70 {
                chdir(running[random.below(running.count)])
            } else {
                exit(leafOften())
            }
        }
        synced = world.events.count
    }
}
