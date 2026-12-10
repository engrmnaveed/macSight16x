// SPDX-License-Identifier: Apache-2.0

import Foundation

extension BurstGrouper {
    /// What the limit in all reads of a subject: how many of its bursts are open, and its oldest open burst that a
    /// limit may seal, if it has one.
    struct Standing: Equatable, Sendable {
        let open: Int
        let oldest: DeadlineEntry?
    }

    /// A subject's standing as it was when pushed, in the order the limit in all takes subjects: the most open bursts
    /// first, then the earlier first sighting of its oldest candidate, then the burst opened first. An entry is stale
    /// once the subject's standing has changed.
    struct Rank: HeapEntry {
        let open: Int
        let oldest: DeadlineEntry
        let subject: BurstKey.Subject

        func comesBefore(_ other: Rank) -> Bool {
            open > other.open || (open == other.open && oldest.comesBefore(other.oldest))
        }
    }

    /// Seals what a limit needs sealed before one more burst opens for `group` (the lead's ruling W3): at the limit for
    /// one subject and class, that subject's oldest candidate of that class; at the limit in all, the oldest candidate
    /// of the subject with the most open bursts. A candidate is any open burst but a held line with an open
    /// connection. When there is none, nothing is sealed.
    mutating func makeRoom(in group: BurstKey.Group, at time: Date) {
        let seal = Burst.Seal(reason: .limit, time: time)
        if let members = groups[group], members.count >= configuration.openBurstsPerSubjectAndClass,
           let oldest = oldestCandidate(members, group.kind)
        {
            self.seal(oldest.burst, seal)
        }
        guard open.count >= configuration.openBursts else { return }
        rankChanged()
        if let oldest = mostOpenSubjectsOldest() {
            self.seal(oldest, seal)
        }
    }

    /// Whether a limit may seal an open burst: any but a held line with an open connection.
    func isCandidate(_ burst: BurstID, _ kind: BurstKey.Kind) -> Bool {
        kind != .held || states.read(burst) { $0.openMembers.isEmpty } == true
    }

    /// The oldest candidate among the open bursts of one subject and class.
    func oldestCandidate(_ members: [DeadlineEntry], _ kind: BurstKey.Kind) -> DeadlineEntry? {
        var oldest: DeadlineEntry?
        for entry in members where oldest.map({ entry.comesBefore($0) }) ?? true {
            if isCandidate(entry.burst, kind) {
                oldest = entry
            }
        }
        return oldest
    }

    /// The oldest candidate of the subject with the most open bursts: the top of the ranking once its stale entries
    /// are gone. Each change to a subject pushes one entry, so this costs a logarithm of the entries, amortized.
    private mutating func mostOpenSubjectsOldest() -> BurstID? {
        while let top = ranking.first {
            if standings[top.subject] == Standing(open: top.open, oldest: top.oldest) {
                return top.oldest.burst
            }
            ranking.popFirst()
        }
        return nil
    }

    /// Notes that a subject's standing may have changed: one of its bursts opened, was sealed, was first seen earlier,
    /// or became a candidate or stopped being one. Standings are worked out again only when the limit in all needs
    /// them, or once more subjects wait for it than bursts are open, so a stream that stays below the limit pays only
    /// for the note.
    mutating func refresh(_ subject: BurstKey.Subject) {
        changed.insert(subject)
        if changed.count > open.count + 64 {
            rankChanged()
        }
    }

    /// Works out the standing of every subject noted since, and ranks each again whose standing that changed. The
    /// order does not matter: each standing is the subject's own, and the ranking's order is total.
    private mutating func rankChanged() {
        for subject in changed {
            rank(subject)
        }
        // Emptying a set costs its capacity, so only a small one keeps its storage.
        if changed.capacity > 64 {
            changed = []
        } else {
            changed.removeAll(keepingCapacity: true)
        }
    }

    /// Works out a subject's standing, looking through its open bursts: at most
    /// `Configuration.openBurstsPerSubjectAndClass` of each class, and its held lines with an open connection besides.
    private mutating func rank(_ subject: BurstKey.Subject) {
        var count = 0
        var oldest: DeadlineEntry?
        for kind in [BurstKey.Kind.flowing, .held, .stopped] {
            guard let members = groups[BurstKey.Group(subject: subject, kind: kind)] else { continue }
            count += members.count
            if let entry = oldestCandidate(members, kind), oldest.map({ entry.comesBefore($0) }) ?? true {
                oldest = entry
            }
        }
        guard count > 0 else {
            standings[subject] = nil
            return
        }
        let standing = Standing(open: count, oldest: oldest)
        guard standings[subject] != standing else { return }
        standings[subject] = standing
        guard let oldest else { return }
        ranking.push(Rank(open: count, oldest: oldest, subject: subject))
        if ranking.count > 2 * standings.count + 64 {
            ranking.rebuild(standings.compactMap { subject, standing in
                standing.oldest.map { Rank(open: standing.open, oldest: $0, subject: subject) }
            })
        }
    }
}
