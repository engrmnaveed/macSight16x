// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What a candidate did itself while it ran the program it runs now: the contacts and the starts that count for
/// `PossibleAgentRule`, and whether they come close enough together.
struct ProgramWork {
    /// One program the candidate started, once for each time it was seen.
    struct Start {
        let path: ObservedString
        let runner: ScriptRunner?
        let firstSeen: Date
    }

    /// Its own contacts, by their first sightings.
    let contacts: [ModelProviderContact]

    /// The other programs it started, by their first sightings.
    let starts: [Start]

    /// Takes from an activity what is the candidate's own, given its contacts and the processes agents' sessions hold.
    init(of activity: ProgramActivity, contacts: [ModelProviderContact], inAgentsSessions: Set<ProcessKey>) {
        let own = Self.ownProcesses(of: activity, inAgentsSessions: inAgentsSessions)
        let since = activity.runsProgramSince
        self.contacts = contacts
            .filter { own.contains($0.process) && $0.lastSeen >= since }
            .sorted(by: Self.isBefore)
        starts = activity.below
            .compactMap { Self.start($0, by: own, of: activity.candidate, since: since) }
            .sorted(by: Self.isBefore)
    }

    /// The model providers it reached, each once, by their first contacts.
    var providers: [PossibleAgentProposal.Provider] {
        var seen: Set<ModelProviderKey> = []
        return contacts.filter { seen.insert($0.provider).inserted }
            .map { PossibleAgentProposal.Provider(key: $0.provider, basis: $0.basis) }
    }

    /// The programs it started, each once, told apart by the bytes of their paths, by their first sightings.
    var tools: [PossibleAgentProposal.Tool] {
        var seen: Set<[UInt8]> = []
        return starts.filter { seen.insert(Array($0.path.untrusted.utf8)).inserted }
            .map { PossibleAgentProposal.Tool(path: $0.path, runner: $0.runner) }
    }

    /// Whether some window as long as the rule's holds a contact and enough programs: three different ones, or a shell.
    var hasEnoughToolsAroundAContact: Bool {
        let shells = starts.filter { $0.runner == .shell }
        return Self.isAContact(contacts, near: Self.groups(of: PossibleAgentRule.distinctShells, in: shells))
            || Self.isAContact(contacts, near: Self.groups(of: PossibleAgentRule.distinctTools, in: starts))
    }
}

// MARK: Whose work it is

private extension ProgramWork {
    /// The candidate's process, and for an app every process below it that runs the app, ended ones included
    /// (`OwnProgram.isSameApp(_:as:)`). One in an agent's session is left out: its work is that agent's. A shell, an
    /// interpreter or a launcher is its own process alone, and never an app's, also in the app's bundle: it runs what
    /// it is given.
    static func ownProcesses(of activity: ProgramActivity, inAgentsSessions: Set<ProcessKey>) -> Set<ProcessKey> {
        let candidate = activity.candidate
        var own: Set = [candidate.key]
        for process in activity.below
            where !inAgentsSessions.contains(process.key) && OwnProgram.isSameApp(process, as: candidate)
        {
            own.insert(process.key)
        }
        return own
    }

    /// The start a process below the candidate is, or `nil` if it is no tool of the candidate's: it is one of the
    /// candidate's own processes, something else started it or may have, its whole path is not known, it was seen
    /// before the candidate ran this program, it is in the bundle of a candidate that is an app, or it runs the
    /// candidate's very program, which may be the candidate making a copy of itself.
    static func start(
        _ process: ObservedProcess,
        by own: Set<ProcessKey>,
        of candidate: ObservedProcess,
        since: Date
    ) -> Start? {
        guard !own.contains(process.key),
              case let .known(parent) = process.parent, own.contains(parent),
              !isShipped(process, by: candidate),
              case let .known(path) = process.executablePath, !path.isTruncated,
              case let .known(candidatePath) = candidate.executablePath,
              !path.untrusted.utf8.elementsEqual(candidatePath.untrusted.utf8),
              process.firstSeen >= since
        else { return nil }
        return Start(path: path, runner: ScriptRunner(programAt: path), firstSeen: process.firstSeen)
    }

    /// Whether a process runs a program an app ships and the candidate is that app. An interpreter in the same bundle
    /// is not the app, so for it the app's other programs are tools like any.
    static func isShipped(_ process: ObservedProcess, by candidate: ObservedProcess) -> Bool {
        guard case .app = OwnProgram.actor(of: candidate) else { return false }
        return OwnProgram.isInSameBundle(process, as: candidate)
    }

    /// Contacts by first sighting; at one moment by the provider's key, then by what it rests on, so that the order
    /// the caller gave never shows.
    static func isBefore(_ one: ModelProviderContact, _ other: ModelProviderContact) -> Bool {
        if one.firstSeen != other.firstSeen {
            return one.firstSeen < other.firstSeen
        }
        if one.provider != other.provider {
            return one.provider.rawValue < other.provider.rawValue
        }
        return one.basis == .address && other.basis == .boundName
    }

    /// Starts by first sighting; at one moment by the path's bytes.
    static func isBefore(_ one: Start, _ other: Start) -> Bool {
        if one.firstSeen != other.firstSeen {
            return one.firstSeen < other.firstSeen
        }
        return one.path.untrusted.utf8.lexicographicallyPrecedes(other.path.untrusted.utf8)
    }
}

// MARK: How close together

private extension ProgramWork {
    /// For each start, the shortest span from it that holds `count` different programs, in the order of the starts. A
    /// start with too few after it has none.
    ///
    /// Read from the last start back, `nearest` holds the next start of each of the `count` different programs seen
    /// soonest, so the whole takes one pass however many there are.
    static func groups(of count: Int, in starts: [Start]) -> [ClosedRange<Date>] {
        var nearest: [Start] = []
        var groups: [ClosedRange<Date>] = []
        for start in starts.reversed() {
            nearest.removeAll { $0.path.untrusted.utf8.elementsEqual(start.path.untrusted.utf8) }
            nearest.insert(start, at: 0)
            if nearest.count > count {
                nearest.removeLast()
            }
            if nearest.count == count, let last = nearest.last {
                groups.append(start.firstSeen ... last.firstSeen)
            }
        }
        return groups.reversed()
    }

    /// Whether a window holds one of these groups and some moment of a contact.
    ///
    /// A window that holds a group begins at the group's first start at the latest, and ends at its last at the
    /// earliest. So a contact shares one with it when it began within a window's length after the group's first start,
    /// and was last seen within a window's length before its last. Both lists are in order of time, so one pass over
    /// each is enough.
    static func isAContact(_ contacts: [ModelProviderContact], near groups: [ClosedRange<Date>]) -> Bool {
        let window = PossibleAgentRule.window
        var next = 0
        var latest = Date.distantPast
        for group in groups where group.upperBound.timeIntervalSince(group.lowerBound) <= window {
            while next < contacts.count, contacts[next].firstSeen.timeIntervalSince(group.lowerBound) <= window {
                latest = max(latest, contacts[next].lastSeen)
                next += 1
            }
            if group.upperBound.timeIntervalSince(latest) <= window {
                return true
            }
        }
        return false
    }
}
