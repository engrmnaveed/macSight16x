// SPDX-License-Identifier: Apache-2.0

/// What stands over the agents in Glance (A3). Which one is right is the caller's to say, since it goes by what feeds
/// the day.
public enum GlanceActorsHeading: Sendable, Hashable, CaseIterable {
    /// "Active now", where Sight can see what an agent does.
    case activeNow

    /// "Running now", on a day on which connections are only looked at now and then. A look sees that an agent runs,
    /// and not that it is active.
    case runningNow

    /// The heading's words.
    var words: String {
        switch self {
        case .activeNow: GlanceText.activeNow
        case .runningNow: GlanceText.runningNow
        }
    }

    /// What VoiceOver hears of the rows before anything has been read (F1, Loading).
    var loading: String {
        switch self {
        case .activeNow: GlanceText.loadingActiveNow
        case .runningNow: GlanceText.loadingRunningNow
        }
    }
}
