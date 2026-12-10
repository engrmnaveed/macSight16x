// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a look wants a process's signature, most urgent first (architecture §16.9).
public enum SigningPriority: Int, Sendable, Hashable, Comparable, CaseIterable {
    /// A focus process (an agent session's root) or a descendant of one.
    case focus
    /// A process that holds a socket.
    case holdsSocket
    /// An ancestor of a process that holds a socket.
    case ancestorOfHolder
    /// Any other process.
    case rest

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// One process whose signature a look wants: its key, the path the look read for its program, and why.
public struct SigningRequest: Sendable, Hashable {
    public var key: ProcessKey

    /// The path of the program, as the look's process reader reported it. Untrusted.
    public var path: ObservedString

    public var priority: SigningPriority

    /// Makes a request.
    public init(key: ProcessKey, path: ObservedString, priority: SigningPriority) {
        self.key = key
        self.path = path
        self.priority = priority
    }
}

/// How many signature checks one look may start.
public struct SigningBudget: Sendable, Hashable {
    /// The most checks of processes wanted for no other reason (`SigningPriority.rest`).
    public var rest: Int

    /// The checks kept for processes that hold a socket and their ancestors, when that many want one: focus processes
    /// take the rest of the total first, so a flood of new descendants of the focus cannot starve the holders.
    public var holders: Int

    /// The most checks in all. What does not fit waits for a later look.
    public var total: Int

    /// Makes a budget. A figure below zero is zero, and the share kept for holders is at most the total.
    public init(rest: Int, holders: Int, total: Int) {
        self.rest = max(0, rest)
        self.total = max(0, total)
        self.holders = min(max(0, holders), self.total)
    }

    /// The budget proposed from `SIGHT_MEASURE=signing` (architecture §16.9), for a look at `interval`: for each second
    /// of the interval, one check of the rest, two kept for the holders of sockets and their ancestors, and four in
    /// all, so its share of a core stays the same at every interval. A check took about 0.5 to 0.7 ms of CPU, so the
    /// rest cost about 0.07% of a core and the most a look may spend about 0.26%. A figure for the lead to set; at
    /// least one check of the rest a look.
    public static func proposed(for interval: Duration) -> SigningBudget {
        let seconds = max(1, Int(interval.components.seconds))
        return SigningBudget(rest: seconds, holders: 2 * seconds, total: 4 * seconds)
    }
}

/// What one look's plan asks the signing queue to check, and how many wanted checks it left for a later look.
public struct SigningPlan: Sendable, Hashable {
    /// The checks to make, most urgent first.
    public var checks: [SigningRequest]

    /// How many processes wanted a check that the budget left for a later look.
    public var deferred: Int
}

/// What the signing queue knows: the signatures read so far, each with the path it was read for, and the programs
/// whose signature could not be read. Pure.
///
/// A signature belongs to one program. A look that reads another path for a process drops its signature, and wants a
/// new one; the pass, which uses a signature only with the path it was read for, never reports a stale one. A
/// signature is kept until its process is let go (`forget(_:)`), so every look can pass every signature known, and a
/// record does not flap between known and not reported. A check that failed is wanted again after `retryAfter` plans.
///
/// Each plan is cut to the look's budget, most urgent first, with a share kept for the holders of sockets and their
/// ancestors (`SigningBudget.holders`).
public struct SigningBook: Sendable, Equatable {
    /// The signatures read, by process.
    public private(set) var signatures: [ProcessKey: SignatureReading] = [:]

    /// A program whose signature could not be read: refused, or not supported, which covers a check that did not run
    /// to an answer, such as a file on disk that no longer matches the running code.
    public struct Unreadable: Sendable, Hashable {
        /// The path of the program it was tried for.
        public var path: ObservedString

        /// The plan from which it may be tried again (`plans`).
        public var retryAt: Int
    }

    /// How many plans after the one that made a check that failed the check is wanted again, if the process still
    /// runs that program: twelve, a minute at five seconds and twelve seconds at one. A failure may pass, as while an
    /// app is updated in place, so it is never kept for the process's life.
    public static let retryAfter = 12

    /// For each process whose signature could not be read, the program it was tried for and when to try again.
    public private(set) var unreadable: [ProcessKey: Unreadable] = [:]

    /// How many plans the book has made.
    public private(set) var plans = 0

    /// Makes an empty book.
    public init() {}

    /// Takes in what a look wants, and returns the checks to make, most urgent first, within the budget.
    ///
    /// A signature or a failure noted for another path than the request's is dropped: the program changed. A process
    /// whose signature is known, or could not be read, for the request's path needs no check.
    public mutating func plan(_ requests: [SigningRequest], budget: SigningBudget) -> SigningPlan {
        plans += 1
        var wanted: [SigningRequest] = []
        for request in requests {
            if let known = signatures[request.key] {
                if known.path == request.path {
                    continue
                }
                signatures[request.key] = nil
            }
            if let tried = unreadable[request.key] {
                if tried.path == request.path, plans < tried.retryAt {
                    continue
                }
                unreadable[request.key] = nil
            }
            wanted.append(request)
        }
        let checks = Self.cut(wanted, to: budget)
        return SigningPlan(checks: checks, deferred: wanted.count - checks.count)
    }

    /// The checks a budget allows of what is wanted, most urgent first: the holders of sockets and their ancestors
    /// keep their share of the total, as far as they want it, the focus takes the rest of it first, and the rest is cut
    /// to its own figure.
    static func cut(_ wanted: [SigningRequest], to budget: SigningBudget) -> [SigningRequest] {
        // Most urgent first; among equals, in the order the look listed them.
        let ordered = wanted.enumerated().sorted { lhs, rhs in
            (lhs.element.priority, lhs.offset) < (rhs.element.priority, rhs.offset)
        }.map(\.element)
        let holders = ordered.count { $0.priority == .holdsSocket || $0.priority == .ancestorOfHolder }
        let focusRoom = budget.total - min(budget.holders, holders)
        var checks: [SigningRequest] = []
        var focus = 0
        var rest = 0
        for request in ordered where checks.count < budget.total {
            switch request.priority {
            case .focus:
                guard focus < focusRoom else { continue }
                focus += 1
            case .holdsSocket, .ancestorOfHolder:
                break
            case .rest:
                guard rest < budget.rest else { continue }
                rest += 1
            }
            checks.append(request)
        }
        return checks
    }

    /// Notes what a check found. A process that was gone, or whose program changed while it was read, is left to be
    /// asked again.
    public mutating func record(_ request: SigningRequest, _ result: Result<SignatureReading, ReadFailure>) {
        switch result {
        case let .success(reading):
            signatures[request.key] = reading
            unreadable[request.key] = nil
        case .failure(.gone):
            break
        case .failure(.refused), .failure(.notSupported):
            signatures[request.key] = nil
            unreadable[request.key] = Unreadable(path: request.path, retryAt: plans + Self.retryAfter)
        }
    }

    /// Forgets processes nothing will ask about again: the keys the provider's table let go of.
    public mutating func forget(_ keys: some Sequence<ProcessKey>) {
        for key in keys {
            signatures[key] = nil
            unreadable[key] = nil
        }
    }
}
