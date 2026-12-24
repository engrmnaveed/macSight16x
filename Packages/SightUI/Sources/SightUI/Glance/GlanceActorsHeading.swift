// SPDX-License-Identifier: Apache-2.0

/// What stands over the agents in Glance (A3). Which one is right is the caller's to say, since it goes by what feeds
/// the day and by how far the day was read.
public enum GlanceActorsHeading: Sendable, Hashable, CaseIterable {
    /// "Active now", where Sight can see what an agent does.
    case activeNow

    /// "Running now", on a day on which connections are only looked at now and then. A look sees that an agent runs,
    /// and not that it is active.
    case runningNow

    /// "Active", in place of "Active now" over rows that are not of now: the connections were read less far than that,
    /// as the line under the rows says, and an agent listed there may have quit since.
    case active

    /// "Running", in place of "Running now", for the same reason.
    case running

    /// The heading of the same kind of day once it is read up to now, which what loads stands under.
    public var ofNow: GlanceActorsHeading {
        switch self {
        case .activeNow, .active: .activeNow
        case .runningNow, .running: .runningNow
        }
    }

    /// The heading's words.
    var words: String {
        switch self {
        case .activeNow: GlanceText.activeNow
        case .runningNow: GlanceText.runningNow
        case .active: GlanceText.active
        case .running: GlanceText.running
        }
    }

    /// What VoiceOver hears of the rows before anything has been read (F1, Loading).
    var loading: String {
        switch self {
        case .activeNow, .active: GlanceText.loadingActiveNow
        case .runningNow, .running: GlanceText.loadingRunningNow
        }
    }
}
