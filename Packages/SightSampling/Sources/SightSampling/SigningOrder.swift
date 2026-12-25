// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Which processes of a look want their signature checked, and how urgently (the plan's order of checks): focus
/// processes and their descendants, then processes that hold a socket, then their ancestors, then the rest. Pure.
public enum SigningOrder {
    /// How far a walk up the parent links goes: as far as the pass's own walks.
    static let walkLimit = 1024

    /// One request for each process the look identified whose program's path it read, in the order listed. A process
    /// whose path is not known gets none: a signature is used only with the path it was read for.
    public static func requests(
        for processes: [ProcessFacts],
        focus: Set<ProcessKey>,
        socketHolders: Set<ProcessKey>
    ) -> [SigningRequest] {
        var parent: [ProcessKey: ProcessKey] = [:]
        for facts in processes {
            if case let .known(key) = facts.parent, key != facts.key {
                parent[facts.key] = key
            }
        }
        var ancestorsOfHolders: Set<ProcessKey> = []
        for holder in socketHolders {
            var current = parent[holder]
            var steps = 0
            while let key = current, steps < walkLimit, ancestorsOfHolders.insert(key).inserted {
                current = parent[key]
                steps += 1
            }
        }
        var inFocus: [ProcessKey: Bool] = [:]
        return processes.compactMap { facts in
            guard case let .known(path) = facts.executablePath else { return nil }
            let priority: SigningPriority = if isInFocus(facts.key, focus: focus, parent: parent, memo: &inFocus) {
                .focus
            } else if socketHolders.contains(facts.key) {
                .holdsSocket
            } else if ancestorsOfHolders.contains(facts.key) {
                .ancestorOfHolder
            } else {
                .rest
            }
            return SigningRequest(key: facts.key, path: path, priority: priority)
        }
    }

    /// The requests, each with the nearest process above it that is asked for too and whose signature the stream has
    /// not told (`SigningRequest.above`). `record` gives the stream's record of a process, one that waits or has
    /// exited included: who started whom is what the stream said, as the session engine takes it, and not what the
    /// system says once a parent has exited.
    static func linked(
        _ requests: [SigningRequest],
        record: (ProcessKey) -> ObservedProcess?
    ) -> [SigningRequest] {
        let untold = Set(requests.filter { record($0.key)?.signing.isKnown == false }.map(\.key))
        guard !untold.isEmpty else { return requests }
        // For each process a walk passed, the nearest one at or above it that is still to be told, if there is one.
        var nearest: [ProcessKey: ProcessKey?] = [:]
        return requests.map { request in
            guard untold.contains(request.key) else { return request }
            var passed: [ProcessKey] = []
            var found: ProcessKey?
            var current = record(request.key)?.parent.knownKey
            while let key = current, key != request.key, passed.count < walkLimit {
                if let known = nearest[key] {
                    found = known
                    break
                }
                passed.append(key)
                if untold.contains(key) {
                    found = key
                    break
                }
                current = record(key)?.parent.knownKey
            }
            for key in passed {
                nearest[key] = .some(found)
            }
            var linked = request
            linked.above = found
            return linked
        }
    }

    /// Whether a process is a focus process or descends from one, each chain walked once.
    static func isInFocus(
        _ key: ProcessKey,
        focus: Set<ProcessKey>,
        parent: [ProcessKey: ProcessKey],
        memo: inout [ProcessKey: Bool]
    ) -> Bool {
        var path: [ProcessKey] = []
        var seen: Set<ProcessKey> = []
        var current: ProcessKey? = key
        var answer = false
        while let next = current, path.count < walkLimit {
            if let known = memo[next] {
                answer = known
                break
            }
            if focus.contains(next) {
                answer = true
                path.append(next)
                break
            }
            guard seen.insert(next).inserted else { break }
            path.append(next)
            current = parent[next]
        }
        for passed in path {
            memo[passed] = answer
        }
        return answer
    }
}
