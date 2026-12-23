// SPDX-License-Identifier: Apache-2.0

/// How long a hold waits and what it becomes when nobody answers, fixed by the settings when its first flow was paused.
/// A setting changed later is for later holds.
public struct HoldTerms: Sendable, Hashable, Codable {
    /// How long it waits once shown, in seconds. It starts over when the prompt was out of sight in between.
    public let countdownSeconds: UInt16

    /// The steady reading it ends at whether it was shown or not: the cap, counted from the pause.
    public let latest: Int64

    /// What its flows become when the prompt named it for its whole countdown and nobody answered.
    public let onTimeout: PolicySettings.TimeoutVerdict

    /// What its flows become when it ends with nobody asked: the prompt never named it in sight of the person, or for
    /// less than its whole countdown. That is Stop where the person asked to be asked, by a rule or an Always ask
    /// entry, since that is never passed over unasked; else as `onTimeout`.
    public let onTimeoutUnshown: PolicySettings.TimeoutVerdict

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
        onTimeoutUnshown = HoldKind(held.reason).isAskedFor ? .stop : onTimeout
    }

    /// Whether a hold the prompt named, in sight, from `shown` on had its whole countdown there by a steady reading.
    func isCountdownOver(shownAt shown: Int64?, by steady: Int64) -> Bool {
        shown.map { HoldMoment.steady($0, plusSeconds: countdownSeconds) <= steady } ?? false
    }

    /// What its flows become when nobody answered: whether anybody was asked depends on the whole countdown.
    func unanswered(wasAsked: Bool) -> PolicySettings.TimeoutVerdict {
        wasAsked ? onTimeout : onTimeoutUnshown
    }

    /// The steady reading the hold ends at: its countdown from when it was shown, or the cap if that comes first or it
    /// has not been shown.
    func deadline(shownAt shown: Int64?) -> Int64 {
        shown.map { min(latest, HoldMoment.steady($0, plusSeconds: countdownSeconds)) } ?? latest
    }
}
