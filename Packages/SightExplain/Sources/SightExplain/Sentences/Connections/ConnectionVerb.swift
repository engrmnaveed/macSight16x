// SPDX-License-Identifier: Apache-2.0

/// The verb a day's connections are told with at 1×, which goes by what the day's sources can tell and never by what a
/// connection holds, so that no line changes the words of another (the lead's rulings R3 on M2-13 and on its
/// Activity). `TimelineCoverage` says which one a day takes. A session's start goes by it too, so that no line of a day
/// says more than the others.
public enum ConnectionVerb: Sendable, Hashable, CaseIterable {
    /// "is talking to", "talked to": the copy guide's (§1, §3), where some source counts what a connection carries. A
    /// session "started working in acme-api".
    case talking

    /// "is connected to", "was connected to", where none does. Sight then sees that a connection was open and no more:
    /// not that anything went over it, nor who opened it (`ConnectedKey`). A session "started in acme-api".
    case connected
}
