// SPDX-License-Identifier: Apache-2.0

/// How long a hold waits and what it becomes when nobody answers, fixed by the settings when its first flow was paused.
/// A setting changed later is for later holds.
public struct HoldTerms: Sendable, Hashable, Codable {
    /// How long it waits once shown, in seconds.
    public let countdownSeconds: UInt16

    /// The steady reading it ends at whether it was shown or not: the cap, counted from the pause.
    public let latest: Int64

    /// What its flows become when nobody answers.
    public let onTimeout: PolicySettings.TimeoutVerdict

    /// The terms for a flow held now: an agent's or a bot's session takes the default for agents, anything else the
    /// default for apps.
    public init(settings: PolicySettings, for held: HeldFlow) {
        countdownSeconds = settings.holdTimeoutSeconds
        latest = HoldMoment.steady(held.paused.steady, plusSeconds: settings.holdCapSeconds)
        onTimeout = if case .session = held.key.actor {
            settings.agentTimeout
        } else {
            settings.appTimeout
        }
    }

    /// The steady reading the hold ends at: its countdown from when it was shown, or the cap if that comes first or it
    /// has not been shown.
    func deadline(shownAt shown: Int64?) -> Int64 {
        shown.map { min(latest, HoldMoment.steady($0, plusSeconds: countdownSeconds)) } ?? latest
    }
}
