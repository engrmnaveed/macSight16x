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

    /// The nearest process above it that the same look asks for and the stream has told no signature of, or `nil` if
    /// there is none: that one is checked first (`SigningBook`).
    public var above: ProcessKey?

    /// Makes a request.
    public init(key: ProcessKey, path: ObservedString, priority: SigningPriority, above: ProcessKey? = nil) {
        self.key = key
        self.path = path
        self.priority = priority
        self.above = above
    }
}

/// How many signature checks one look may start.
public struct SigningBudget: Sendable, Hashable {
    /// The most checks of processes wanted for no other reason (`SigningPriority.rest`).
    public var rest: Int

    /// The checks kept for processes that hold a socket and their ancestors, when that many want one: focus processes
    /// take the rest of the total first, so a flood of new descendants of the focus cannot starve the holders.
    public var holders: Int

    /// Of `holders`, the checks kept for the ancestors of processes that hold a socket, when that many want one: the
    /// holders cannot take them, so a flood of holders cannot starve the ancestors whose signatures attribution needs.
    public var ancestors: Int

    /// The most checks in all. What does not fit waits for a later look.
    public var total: Int

    /// Makes a budget. A figure below zero is zero, the share kept for holders is at most the total, and the part of it
    /// kept for their ancestors at most the holders' share.
    public init(rest: Int, holders: Int, ancestors: Int = 0, total: Int) {
        self.rest = max(0, rest)
        self.total = max(0, total)
        self.holders = min(max(0, holders), self.total)
        self.ancestors = min(max(0, ancestors), self.holders)
    }

    /// The budget proposed from `SIGHT_MEASURE=signing` (architecture §16.9), for a look at `interval`: for each second
    /// of the interval, one check of the rest, two kept for the holders of sockets and their ancestors, one of those
    /// two for the ancestors alone, and four in all, so its share of a core stays the same at every interval. A check
    /// took about 0.5 to 0.7 ms of CPU, so the rest cost about 0.07% of a core and the most a look may spend about
    /// 0.26%. A figure for the lead to set; at least one check of the rest a look.
    public static func proposed(for interval: Duration) -> SigningBudget {
        let seconds = max(1, Int(interval.components.seconds))
        return SigningBudget(rest: seconds, holders: 2 * seconds, ancestors: seconds, total: 4 * seconds)
    }

    /// The budget until the first pass is over (`FirstPass`), for a look at `interval`: thirty checks for each second
    /// of it, all of which the rest may have, with half kept for the holders of sockets and their ancestors and half
    /// of that for the ancestors alone, as in the ordinary budget. Nobody can say that no agent runs until every
    /// program that ran at the start has been asked for, so more of a core is spent until then: worked out and not
    /// measured, about 2% of one for half a minute with 870 processes (architecture §16.9).
    public static func firstPass(for interval: Duration) -> SigningBudget {
        let total = 30 * max(1, Int(interval.components.seconds))
        return SigningBudget(rest: total, holders: total / 2, ancestors: total / 4, total: total)
    }
}

/// What one look's plan asks the signing queue to check, and how many wanted checks it left for a later look.
public struct SigningPlan: Sendable, Hashable {
    /// The checks to make, in this order: most urgent first, each after those it waits for (`SigningRequest.above`).
    public var checks: [SigningRequest]

    /// How many processes wanted a check that the budget left for a later look.
    public var deferred: Int

    /// Makes a plan.
    public init(checks: [SigningRequest], deferred: Int) {
        self.checks = checks
        self.deferred = deferred
    }
}

/// What the signing queue knows: the signatures read so far, each with the path it was read for, and the programs
/// whose signature could not be read. Pure.
///
/// A signature belongs to one program. A look that reads another path for a process drops its signature, and wants a
/// new one; the pass, which uses a signature only with the path it was read for, never reports a stale one. A
/// signature is kept until its process is let go (`forget(_:)`), so every look can pass every signature known, and a
/// record does not flap between known and not reported. A check that failed is wanted again after `retryAfter` plans,
/// then after twice and four times that (`retryDelays`), each a retry that ranks after the first checks of its
/// priority.
///
/// Each plan is cut to the look's budget, most urgent first and first checks before retries among equals, with a share
/// kept for the holders of sockets and their ancestors (`SigningBudget.holders`), and within it one for the ancestors
/// alone (`SigningBudget.ancestors`).
///
/// **No check is planned before that of a process above it.** One that wants a check itself comes first, in the place
/// and from the share of the one below that needs it, or neither is planned. The session engine finds an agent when its
/// signature is told, and one that was told before the agent above it has begun a session of its own by then, which
/// nothing takes back (actors-and-agents §4). One above whose check failed is waited for no longer until it is due
/// again.
public struct SigningBook: Sendable, Equatable {
    /// The signatures read, by process.
    public private(set) var signatures: [ProcessKey: SignatureReading] = [:]

    /// A program whose signature could not be read, including a check that ran out of time.
    public struct Unreadable: Sendable, Hashable {
        /// Why the most recent check failed.
        public var failure: ReadFailure

        /// The path of the program it was tried for.
        public var path: ObservedString

        /// The plan from which it may be tried again (`plans`).
        public var retryAt: Int

        /// How many checks of this program have failed in a row.
        public var failures: Int
    }

    /// How many plans after the one that made a check that failed the check is wanted again, if the process still
    /// runs that program: twelve, a minute at five seconds and twelve seconds at one. A failure may pass, as while an
    /// app is updated in place, so it is never kept for the process's life.
    public static let retryAfter = 12

    /// How many plans after each failure in a row a check is wanted again: twelve after the first, twenty-four after
    /// the second, and forty-eight after the third and every later one (four minutes at five seconds, forty-eight
    /// seconds at one). A program that never answers then costs one check every forty-eight plans, ranked after the
    /// first checks of its priority.
    public static let retryDelays = [retryAfter, 2 * retryAfter, 4 * retryAfter]

    /// For each process whose signature could not be read, the program it was tried for and when to try again.
    public private(set) var unreadable: [ProcessKey: Unreadable] = [:]

    /// How many plans the book has made.
    public private(set) var plans = 0

    /// Makes an empty book.
    public init() {}

    /// Takes in what a look wants, and returns the checks to make, most urgent first, within the budget, and none
    /// before that of a process above it.
    ///
    /// A signature or a failure noted for another path than the request's is dropped: the program changed. A process
    /// whose signature is known for the request's path needs no check, nor one whose check of that path failed until
    /// its retry is due; a retry ranks after the first checks of its priority.
    public mutating func plan(_ requests: [SigningRequest], budget: SigningBudget) -> SigningPlan {
        plan(requests, budget: budget, skipping: { _ in false })
    }

    /// A check left behind cannot be tried again yet. Skip it before spending budget, but keep its link to any
    /// ancestor that still needs a check.
    package mutating func plan(
        _ requests: [SigningRequest], budget: SigningBudget, skipping: (SigningRequest) -> Bool
    ) -> SigningPlan {
        plans += 1
        var wanted: [Wanted] = []
        for request in requests {
            if let known = signatures[request.key] {
                if known.path == request.path {
                    continue
                }
                signatures[request.key] = nil
            }
            var isRetry = false
            if let tried = unreadable[request.key] {
                if tried.path == request.path {
                    guard plans >= tried.retryAt else { continue }
                    isRetry = true
                } else {
                    unreadable[request.key] = nil
                }
            }
            if !skipping(request) {
                wanted.append(Wanted(request: request, isRetry: isRetry))
            }
        }
        let above = wanted.isEmpty ? [:] : requests.reduce(into: [ProcessKey: ProcessKey]()) { above, request in
            above[request.key] = request.above
        }
        let checks = Self.cut(wanted, above: above, to: budget)
        return SigningPlan(checks: checks, deferred: wanted.count - checks.count)
    }

    /// One check a plan wants, and whether it retries a check of the same program that failed.
    struct Wanted {
        var request: SigningRequest
        var isRetry: Bool
    }

    /// The checks a budget allows of what is wanted, most urgent first and first checks before retries among equals:
    /// the holders of sockets and their ancestors keep their share of the total, as far as they want it, and within it
    /// the ancestors keep theirs, which the holders cannot take; the focus takes the rest of the total first; and the
    /// rest is cut to its own figure. `above` gives the process each request names above it, of those that want a check
    /// and those that do not: what one waits for is taken right before it and counts as the one that waits does, and
    /// one whose line does not fit is left for a later look.
    static func cut(
        _ wanted: [Wanted],
        above: [ProcessKey: ProcessKey],
        to budget: SigningBudget
    ) -> [SigningRequest] {
        // Most urgent first; first checks before retries; among equals, in the order the look listed them.
        let ordered = wanted.enumerated().sorted { lhs, rhs in
            let left = (lhs.element.request.priority, lhs.element.isRetry ? 1 : 0, lhs.offset)
            let right = (rhs.element.request.priority, rhs.element.isRetry ? 1 : 0, rhs.offset)
            return left < right
        }.map(\.element.request)
        var cut = Cut(budget: budget, waiting: ordered)
        // Room is asked for before each line is walked, so no more lines are walked than checks are made.
        for request in ordered where cut.hasRoom(for: request.priority) {
            for next in cut.line(to: request, above: above) {
                guard cut.hasRoom(for: request.priority) else { break }
                cut.take(next, as: request.priority)
            }
        }
        return cut.checks
    }

    /// The checks a budget allows, while they are taken one by one.
    private struct Cut {
        let budget: SigningBudget
        var checks: [SigningRequest] = []
        /// What wants a check and has not been taken.
        private var waiting: [ProcessKey: SigningRequest]
        /// How many of those hold a socket, and how many are above one that does.
        private var holders: Int
        private var ancestors: Int
        /// How many were taken for processes wanted for no other reason.
        private var rest = 0

        init(budget: SigningBudget, waiting ordered: [SigningRequest]) {
            self.budget = budget
            waiting = Dictionary(ordered.map { ($0.key, $0) }) { first, _ in first }
            holders = ordered.count { $0.priority == .holdsSocket }
            ancestors = ordered.count { $0.priority == .ancestorOfHolder }
        }

        /// The request and those above it that still wait, the highest first; none if it was taken for another.
        /// Whatever lies above one that was taken was taken before it. A loop ends at the first one met again.
        func line(to request: SigningRequest, above: [ProcessKey: ProcessKey]) -> [SigningRequest] {
            guard waiting[request.key] != nil else { return [] }
            var line = [request]
            var met: Set<ProcessKey> = [request.key]
            var current = above[request.key]
            while let key = current, met.insert(key).inserted {
                if let next = waiting[key] {
                    line.append(next)
                }
                current = above[key]
            }
            return line.reversed()
        }

        /// Whether one more check may be made for a process of this priority. Those weighed before it were of its
        /// priority or above, so what the shares keep back is for those less urgent that still wait.
        func hasRoom(for priority: SigningPriority) -> Bool {
            switch priority {
            case .focus: checks.count < budget.total - min(budget.holders, holders + ancestors)
            case .holdsSocket: checks.count < budget.total - min(budget.ancestors, ancestors)
            case .ancestorOfHolder: checks.count < budget.total
            case .rest: checks.count < budget.total && rest < budget.rest
            }
        }

        /// Takes a check, for a process of this priority.
        mutating func take(_ request: SigningRequest, as priority: SigningPriority) {
            waiting[request.key] = nil
            holders -= request.priority == .holdsSocket ? 1 : 0
            ancestors -= request.priority == .ancestorOfHolder ? 1 : 0
            rest += priority == .rest ? 1 : 0
            checks.append(request)
        }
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
        case let .failure(failure):
            signatures[request.key] = nil
            let before = unreadable[request.key].flatMap { $0.path == request.path ? $0.failures : nil } ?? 0
            let delay = Self.retryDelays[min(before, Self.retryDelays.count - 1)]
            unreadable[request.key] = Unreadable(
                failure: failure, path: request.path, retryAt: plans + delay, failures: before + 1
            )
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
