// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What System Configuration has said: the interfaces it was asked about, their kinds by name, how many answers in a
/// row have left out each port that is being kept, and which interfaces a request under way asks about.
struct NetworkKindsAnswer: Sendable, Equatable {
    /// The interfaces present when it was asked, and present ever since.
    var answered: Set<ObservedString> = []
    /// Its kind for each listed interface among them.
    var listed: [ObservedString: NetworkInterfaceKind] = [:]
    /// For each port kept although the latest answers left it out, how many answers in a row did.
    var misses: [ObservedString: Int] = [:]
    /// The interfaces a request under way asks about, less those that went away since it was made: an answer
    /// produced while an interface was gone says nothing about the one that came back under its name.
    var requested: Set<ObservedString> = []

    /// Forgets interfaces that are no longer present, in what was answered and in what a request under way asks.
    mutating func keepOnly(_ present: Set<ObservedString>) {
        answered.formIntersection(present)
        listed = listed.filter { present.contains($0.key) }
        misses = misses.filter { present.contains($0.key) }
        requested.formIntersection(present)
    }

    /// Notes a request about the interfaces `names`.
    mutating func request(_ names: Set<ObservedString>) {
        requested = names
    }

    /// Takes the answer to the request under way. A known answer covers the requested interfaces still present; a
    /// port this state knows, among them and left out of the answer, keeps its kind until `limit` answers in a row
    /// have left it out. An unknown answer changes nothing but ends the request.
    mutating func receive(_ answer: Observed<[ObservedString: NetworkInterfaceKind]>, keepingPortsFor limit: Int) {
        let names = requested
        requested = []
        guard case let .known(answer) = answer else { return }
        var next = NetworkKindsAnswer(answered: names, listed: answer.filter { names.contains($0.key) })
        for (name, kind) in listed where kind.countsTowardTotals && answer[name] == nil && names.contains(name) {
            let missed = (misses[name] ?? 0) + 1
            if missed <= limit {
                next.listed[name] = kind
                next.misses[name] = missed
            }
        }
        self = next
    }
}
