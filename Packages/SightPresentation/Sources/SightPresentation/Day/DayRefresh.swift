// SPDX-License-Identifier: Apache-2.0

/// What has a page of the day ask for a newer one while it can be seen. Coming into sight always does.
///
/// A page has one of the two and never both: with a minute of its own beside a source that tells of new data, the day
/// would be read by two clocks.
public enum DayRefresh: Sendable, Hashable {
    /// The view's own minute tick, as in demo mode, whose day tells nobody that it went on.
    case everyMinute
    /// Being told that the day has new data, once a minute, as in live mode: the times on the page move on with it
    /// too.
    case whenTold
}
