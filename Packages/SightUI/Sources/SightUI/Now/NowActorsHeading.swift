// SPDX-License-Identifier: Apache-2.0

/// What stands over the agents of the Now page (B1). Which one is right is the caller's to say, since it goes by what
/// feeds the day and by how far the day was read, as `GlanceActorsHeading` does.
public enum NowActorsHeading: Sendable, Hashable, CaseIterable {
    /// "Working now", where Sight can see what an agent does.
    case workingNow

    /// "Running now", on a day on which connections are only looked at now and then. A look sees that an agent runs,
    /// and not that it works.
    case runningNow

    /// "Working", in place of "Working now" over rows that are not of now: the connections were read less far than
    /// that, as the line under the rows says, and an agent listed there may have quit since.
    case working

    /// "Running", in place of "Running now", for the same reason.
    case running

    /// The heading of the same kind of day once it is read up to now, which what loads stands under.
    public var ofNow: NowActorsHeading {
        switch self {
        case .workingNow, .working: .workingNow
        case .runningNow, .running: .runningNow
        }
    }

    /// The heading's words.
    var words: String {
        switch self {
        case .workingNow: NowText.workingNow
        case .runningNow: GlanceText.runningNow
        case .working: NowText.working
        case .running: GlanceText.running
        }
    }

    /// What VoiceOver hears of the page before anything has been read.
    var loading: String {
        switch self {
        case .workingNow, .working: NowText.loadingWorkingNow
        case .runningNow, .running: GlanceText.loadingRunningNow
        }
    }
}
