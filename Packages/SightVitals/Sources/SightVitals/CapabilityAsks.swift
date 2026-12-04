// SPDX-License-Identifier: Apache-2.0

/// Which sources the sampler is to ask again what they can tell, and which it is asking now. Pure, so it can be
/// tested with exact times.
///
/// However many reasons to ask a source come up, at most one request to it is under way, and at most one more is
/// remembered to follow it, so nothing can pile requests up (docs/engineering/architecture.md §6.2).
struct CapabilityAsks: Sendable {
    /// How often a source that is unavailable, or whose last read failed, is asked again, in whole seconds.
    static let recheckSeconds: Int64 = 60

    /// Waiting to be asked, in the order the reasons came up.
    private var due: [MetricSourceID] = []
    private var underWay: Set<MetricSourceID> = []
    /// Asked for again while a request was under way: one more request follows it.
    private var again: Set<MetricSourceID> = []
    /// The sources asked again at a slow rate: unavailable, or their last read failed.
    private var struggling: Set<MetricSourceID> = []
    /// The last multiple of `recheckSeconds` at which the struggling sources were asked.
    private var recheckedAt: Int64 = 0
    /// When each source was last asked because one of its readings was dropped, in seconds since the run started.
    private var askedAfterDrop: [MetricSourceID: Int64] = [:]

    /// Whether any source is waiting to be asked.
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

    /// Notes a reason to ask a source. While a request to it is under way, one more is remembered to follow it;
    /// further reasons add nothing.
    mutating func want(_ source: MetricSourceID) {
        if underWay.contains(source) {
            again.insert(source)
        } else if !due.contains(source) {
            due.append(source)
        }
    }

    /// Notes that a reading of a source was dropped, which is a reason to ask it, at most once in `recheckSeconds`.
    mutating func wantAfterDrop(_ source: MetricSourceID, at now: Duration) {
        let seconds = now.components.seconds
        if let last = askedAfterDrop[source], seconds - last < Self.recheckSeconds {
            return
        }
        askedAfterDrop[source] = seconds
        want(source)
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

    /// Takes the sources waiting to be asked, in order, and marks a request to each as under way. Each must be
    /// followed by `finished`.
    mutating func start() -> [MetricSourceID] {
        let starting = due
        due = []
        underWay.formUnion(starting)
        return starting
    }

    /// Records that a request has ended. If the source was asked for again meanwhile, it waits to be asked once more.
    mutating func finished(_ source: MetricSourceID) {
        underWay.remove(source)
        if again.remove(source) != nil {
            due.append(source)
        }
    }
}
