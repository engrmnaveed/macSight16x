// SPDX-License-Identifier: Apache-2.0

/// How often the meter changes (E2, BAR-4): the two rates NFR-1 sets a limit for, and the two a source is read at,
/// watched and not (docs/engineering/architecture.md §6.3).
///
/// The raw value is the number of seconds, and what the choice is kept as in the settings.
public enum MeterPace: Int, Sendable, Hashable, CaseIterable {
    /// Every second.
    case everySecond = 1
    /// Every five seconds.
    case everyFiveSeconds = 5
}
