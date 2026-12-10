// SPDX-License-Identifier: Apache-2.0

/// The numbers and defaults a policy is evaluated with (policy-engine §4, §6).
public struct PolicySettings: Sendable, Hashable, Codable {
    /// What a hold that times out becomes.
    public enum TimeoutVerdict: String, Sendable, Codable, Hashable, CaseIterable {
        /// The held flows go through.
        case pass
        /// The held flows are dropped.
        case stop
    }

    /// The lowest score that gives Note in Guard.
    public let noteFrom: Int16

    /// The lowest score that gives Hold in Guard.
    public let holdFrom: Int16

    /// How long a shown hold waits for the person, in seconds.
    public let holdTimeoutSeconds: UInt16

    /// The longest any hold waits from the moment its flow was paused, shown or queued, in seconds.
    public let holdCapSeconds: UInt16

    /// What a timed-out hold of an agent or a bot becomes.
    public let agentTimeout: TimeoutVerdict

    /// What a timed-out hold of an app becomes.
    public let appTimeout: TimeoutVerdict

    /// Makes settings, refusing a Note threshold above the Hold threshold, a hold timeout or cap of zero, and a
    /// timeout above the cap. Bounds on the thresholds come with the signals (M3-02), which define the score's range.
    public init(
        noteFrom: Int16,
        holdFrom: Int16,
        holdTimeoutSeconds: UInt16,
        holdCapSeconds: UInt16,
        agentTimeout: TimeoutVerdict,
        appTimeout: TimeoutVerdict
    ) throws(ModelRefusal) {
        guard noteFrom <= holdFrom else { throw .noteAboveHold }
        guard holdTimeoutSeconds > 0, holdCapSeconds > 0 else { throw .holdTimeZero }
        guard holdTimeoutSeconds <= holdCapSeconds else { throw .holdTimeoutAboveCap }
        self.init(
            checked: noteFrom,
            holdFrom,
            holdTimeoutSeconds,
            holdCapSeconds,
            agentTimeout,
            appTimeout
        )
    }

    private init(
        checked noteFrom: Int16,
        _ holdFrom: Int16,
        _ holdTimeoutSeconds: UInt16,
        _ holdCapSeconds: UInt16,
        _ agentTimeout: TimeoutVerdict,
        _ appTimeout: TimeoutVerdict
    ) {
        self.noteFrom = noteFrom
        self.holdFrom = holdFrom
        self.holdTimeoutSeconds = holdTimeoutSeconds
        self.holdCapSeconds = holdCapSeconds
        self.agentTimeout = agentTimeout
        self.appTimeout = appTimeout
    }

    /// The starting values: Note from 3, Hold from 6, a 30-second hold capped at 60 seconds, agents and bots stopped
    /// on a timeout and apps passed.
    public static let standard = PolicySettings(checked: 3, 6, 30, 60, .stop, .pass)

    private enum CodingKeys: String, CodingKey {
        case noteFrom
        case holdFrom
        case holdTimeoutSeconds
        case holdCapSeconds
        case agentTimeout
        case appTimeout
    }

    /// Decodes settings and checks them again.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            noteFrom: container.decode(Int16.self, forKey: .noteFrom),
            holdFrom: container.decode(Int16.self, forKey: .holdFrom),
            holdTimeoutSeconds: container.decode(UInt16.self, forKey: .holdTimeoutSeconds),
            holdCapSeconds: container.decode(UInt16.self, forKey: .holdCapSeconds),
            agentTimeout: container.decode(TimeoutVerdict.self, forKey: .agentTimeout),
            appTimeout: container.decode(TimeoutVerdict.self, forKey: .appTimeout)
        )
    }
}
