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
    public var noteFrom: Int16

    /// The lowest score that gives Hold in Guard.
    public var holdFrom: Int16

    /// How long a shown hold waits for the person, in seconds.
    public var holdTimeoutSeconds: UInt16

    /// The longest any hold waits from the moment its flow was paused, shown or queued, in seconds.
    public var holdCapSeconds: UInt16

    /// What a timed-out hold of an agent or a bot becomes.
    public var agentTimeout: TimeoutVerdict

    /// What a timed-out hold of an app becomes.
    public var appTimeout: TimeoutVerdict

    /// Makes settings.
    public init(
        noteFrom: Int16,
        holdFrom: Int16,
        holdTimeoutSeconds: UInt16,
        holdCapSeconds: UInt16,
        agentTimeout: TimeoutVerdict,
        appTimeout: TimeoutVerdict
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
    public static let standard = PolicySettings(
        noteFrom: 3,
        holdFrom: 6,
        holdTimeoutSeconds: 30,
        holdCapSeconds: 60,
        agentTimeout: .stop,
        appTimeout: .pass
    )
}
