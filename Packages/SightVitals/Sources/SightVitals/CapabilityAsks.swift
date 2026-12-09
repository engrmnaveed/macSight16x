// SPDX-License-Identifier: Apache-2.0

/// Which sources the sampler is to ask again what they can tell, and which it is asking now. Pure, so it can be
/// tested with exact times.
///
/// However many reasons to ask a source come up, at most one request to it is under way, and at most one more is
/// remembered to follow it, so nothing can pile requests up (docs/engineering/architecture.md §6.2). And no request
/// to a source starts in the whole second of the run in which the previous one to it started, so a source is asked
/// at most once a second, whatever it does.
struct CapabilityAsks: Sendable {
    /// How often a source that is unavailable, or whose last read failed, is asked again, in whole seconds.
    static let recheckSeconds: Int64 = 60

    /// Waiting to be asked, in the order the reasons came up.
    private var due: [MetricSourceID] = []
    private var underWay: Set<MetricSourceID> = []
    /// Asked for again while a request was under way: one more request follows it.
    private var again: Set<MetricSourceID> = []
    /// How many requests to each source have started, and how many have ended.
    private var started: [MetricSourceID: Int] = [:]
    private var ended: [MetricSourceID: Int] = [:]
    /// The whole second of the run in which the last request to each source started.
    private var startedIn: [MetricSourceID: Int64] = [:]
    /// The sources asked again at a slow rate: unavailable, or their last read failed.
    private var struggling: Set<MetricSourceID> = []
    /// The last multiple of `recheckSeconds` at which the struggling sources were asked.
    private var recheckedAt: Int64 = 0
    /// When each source was last asked because one of its readings was dropped, in seconds since the run started.
    private var askedAfterDrop: [MetricSourceID: Int64] = [:]

    /// Whether any source is waiting to be asked, now or at a later second.
    var hasDue: Bool {
        !due.isEmpty
    }

    /// Whether a request to a source is under way.
    func isUnderWay(_ source: MetricSourceID) -> Bool {
        underWay.contains(source)
    }

    /// Whether one more request to a source is remembered, to follow the one under way.
    func isRemembered(_ source: MetricSourceID) -> Bool {
        again.contains(source)
    }

    /// Notes a reason to ask a source, and returns the number of the request that will answer it: the next to
    /// start. While a request to it is under way, one more is remembered to follow it; further reasons add nothing.
    @discardableResult
    mutating func want(_ source: MetricSourceID) -> Int {
        if underWay.contains(source) {
            again.insert(source)
        } else if !due.contains(source) {
            due.append(source)
        }
        return started[source, default: 0] + 1
    }

    /// Whether the request numbered `request` to a source, as `want` returned it, has ended.
    func hasEnded(_ request: Int, to source: MetricSourceID) -> Bool {
        ended[source, default: 0] >= request
    }

    /// Notes that a reading of a source was dropped, which is a reason to ask it, at most once in `recheckSeconds`.
    /// Returns whether this drop is the one that leads to a request.
    @discardableResult
    mutating func wantAfterDrop(_ source: MetricSourceID, at now: Duration) -> Bool {
        let seconds = now.components.seconds
        if let last = askedAfterDrop[source], seconds - last < Self.recheckSeconds {
            return false
        }
        askedAfterDrop[source] = seconds
        want(source)
        return true
    }

    /// Says whether a source is struggling: unavailable, or its last read failed.
    mutating func setStruggling(_ source: MetricSourceID, _ isStruggling: Bool) {
        if isStruggling {
            struggling.insert(source)
        } else {
            struggling.remove(source)
        }
    }

    /// Notes a reason to ask each struggling source, once for every multiple of `recheckSeconds` that has passed.
    mutating func recheck(at now: Duration) {
        let boundary = now.components.seconds / Self.recheckSeconds * Self.recheckSeconds
        guard boundary > recheckedAt else { return }
        recheckedAt = boundary
        for source in struggling.sorted(by: { $0.text < $1.text }) {
            want(source)
        }
    }

    /// When to wake for the next slow request, in whole seconds since the run started, or `nil` when no source is
    /// struggling.
    func nextRecheck() -> Int64? {
        struggling.isEmpty ? nil : recheckedAt + Self.recheckSeconds
    }

    /// The first whole second of the run at which a source waiting to be asked may be asked, or `nil` when none is
    /// waiting. It may be now or already past.
    func nextStart() -> Int64? {
        due.map(earliestStart).min()
    }

    /// Takes the sources waiting to be asked that may be asked at `now`, in order, and marks a request to each as
    /// under way. Each must be followed by `finished`. A source asked earlier in the same whole second waits for
    /// the next.
    mutating func start(at now: Duration) -> [MetricSourceID] {
        let second = now.components.seconds
        let starting = due.filter { earliestStart($0) <= second }
        guard !starting.isEmpty else { return [] }
        due.removeAll { starting.contains($0) }
        for source in starting {
            underWay.insert(source)
            started[source, default: 0] += 1
            startedIn[source] = second
        }
        return starting
    }

    /// Records that a request has ended. If the source was asked for again meanwhile, it waits to be asked once more.
    mutating func finished(_ source: MetricSourceID) {
        underWay.remove(source)
        ended[source, default: 0] += 1
        if again.remove(source) != nil {
            due.append(source)
        }
    }

    private func earliestStart(_ source: MetricSourceID) -> Int64 {
        startedIn[source].map { $0 + 1 } ?? 0
    }
}
