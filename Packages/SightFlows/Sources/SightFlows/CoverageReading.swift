// SPDX-License-Identifier: Apache-2.0

/// What a provider was doing in one minute, as far as the pipeline could tell from its capabilities.
public enum CoverageState: Sendable, Hashable, CaseIterable, FlowCoded {
    /// It was looking, or was told of every connection as it happened.
    case looking
    /// A look was overdue (M2-00's sixth part, the provider's status).
    case overdue
    /// The person had turned it off.
    case switchedOff

    /// 0 looking, 1 a look overdue, 2 switched off.
    public var code: Int64 {
        switch self {
        case .looking: 0
        case .overdue: 1
        case .switchedOff: 2
        }
    }
}

/// A count a provider reports at each look, over one minute: its latest value and the most it reached.
public struct CountReading: Sendable, Hashable {
    /// The latest value in the minute.
    public let latest: FlowFact<UInt32>

    /// The most any look in the minute counted, or `nil` when no look in the minute counted.
    public let maximum: UInt32?

    /// Makes a reading, or refuses a maximum below the latest value, or a known latest value with no maximum.
    public init(latest: FlowFact<UInt32>, maximum: UInt32?) throws(FlowValueRefusal) {
        try Self.check(latest: latest, maximum: maximum)
        self.latest = latest
        self.maximum = maximum
    }

    private static func check(latest: FlowFact<UInt32>, maximum: UInt32?) throws(FlowValueRefusal) {
        guard let value = latest.value else { return }
        guard let maximum, maximum >= value else { throw .maximumBelowLatest }
    }
}

/// One minute of one run's coverage: the record of each look's counts that the stream contract left to the store
/// (architecture §16.4, §16.8), kept at minute resolution. A minute with no reading was not observed.
public struct CoverageReading: Sendable, Hashable {
    /// The run.
    public let run: FlowRunID

    /// The minute, as whole minutes since 1 January 1970 in store time.
    public let minute: Int64

    /// The interval in force, or `nil` for a provider with exact times. What sampling could still miss follows from it.
    public let interval: Duration?

    /// What the provider was doing.
    public let state: CoverageState

    /// The processes it could not read.
    public let unreadable: CountReading

    /// The open connections waiting over the limit, not reported.
    public let overLimit: CountReading

    /// The processes waiting over the limit, at the latest look.
    public let processesOverLimit: FlowFact<UInt32>

    /// Makes a reading, or refuses an interval that is not longer than zero.
    public init(
        run: FlowRunID,
        minute: Int64,
        interval: Duration?,
        state: CoverageState,
        unreadable: CountReading,
        overLimit: CountReading,
        processesOverLimit: FlowFact<UInt32>
    ) throws(FlowValueRefusal) {
        try Self.check(interval: interval)
        self.run = run
        self.minute = minute
        self.interval = interval
        self.state = state
        self.unreadable = unreadable
        self.overLimit = overLimit
        self.processesOverLimit = processesOverLimit
    }

    private static func check(interval: Duration?) throws(FlowValueRefusal) {
        guard (interval ?? .seconds(1)) > .zero else { throw .intervalNotPositive }
    }
}
