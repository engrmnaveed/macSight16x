// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What System Configuration has said: the interfaces it was asked about, their kinds by name, and how many answers
/// in a row have left out each port that is being kept.
struct NetworkKindsAnswer: Sendable, Equatable {
    /// The interfaces present when it was asked, and still present.
    var answered: Set<ObservedString> = []
    /// Its kind for each listed interface among them.
    var listed: [ObservedString: NetworkInterfaceKind] = [:]
    /// For each port kept although the latest answers left it out, how many answers in a row did.
    var misses: [ObservedString: Int] = [:]

    /// Forgets interfaces that are no longer present.
    mutating func keepOnly(_ present: Set<ObservedString>) {
        answered.formIntersection(present)
        listed = listed.filter { present.contains($0.key) }
        misses = misses.filter { present.contains($0.key) }
    }

    /// The state after a new answer for the interfaces `names`. A port this state knows, present in `names` and left
    /// out of the answer, keeps its kind until `limit` answers in a row have left it out.
    func updated(
        with answer: [ObservedString: NetworkInterfaceKind],
        for names: Set<ObservedString>,
        keepingPortsFor limit: Int
    ) -> NetworkKindsAnswer {
        var next = NetworkKindsAnswer(answered: names, listed: answer.filter { names.contains($0.key) })
        for (name, kind) in listed where kind.countsTowardTotals && answer[name] == nil && names.contains(name) {
            let missed = (misses[name] ?? 0) + 1
            if missed <= limit {
                next.listed[name] = kind
                next.misses[name] = missed
            }
        }
        return next
    }
}
