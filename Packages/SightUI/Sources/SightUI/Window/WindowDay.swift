// SPDX-License-Identifier: Apache-2.0

/// How the day that the main window shows was seen. It decides the depths the window offers
/// (`MainSection.depths(on:)`; docs/engineering/views.md §7.9): a day of which little is known has nothing to show at
/// the deeper ones.
///
/// It has no list of its cases: the app can name the day seen in full in one way, and a test holds where it does.
public enum WindowDay: Sendable, Hashable {
    /// By looks alone, every few seconds, at the person's own processes: a live day in version 1.0, and the sample day
    /// with `--demo-sampled`.
    case ofLooks

    /// Everything as it happened, with what each connection carried and what was decided for it: the sample day.
    case seenInFull
}
