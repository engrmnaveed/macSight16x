// SPDX-License-Identifier: Apache-2.0

/// A kind of thing Sight records and lets go of after a time (security-privacy §4), and that time.
///
/// This is the one place that says how long. What keeps the records and what tells a person how long they are kept
/// both read it here, so the two cannot differ. A change here changes what is deleted on every Mac that has Sight.
///
/// What is kept for as long as something else names it, such as a program's row, has no time of its own and is not
/// here. Neither is what stays until the person takes it back.
public enum KeptRecord: Sendable, Hashable, CaseIterable {
    /// Each connection, from its end on.
    case connections
    /// When a program was first and last connected to a place, from the last time on.
    case contacts
    /// The folder of a session's project and the name of the app it was started from, from the session's end on.
    case sessionDetails
    /// How many connections each program had, by the minute.
    case connectionMinutes
    /// Where the program of a session is, from the session's end on. By it a session is found whose app joins the list
    /// of browsers, so it is kept as long as the last minute that can name a place.
    case sessionPrograms
    /// How many connections each program had, by the hour, with the service or the kind of place, never an address.
    case connectionHours
    /// Agents' and bots' sessions, from their end on.
    case sessions
    /// When Sight was looking, and when it was not.
    case coverage
    /// Vitals by the minute.
    case vitalsMinutes
    /// Vitals by the quarter of an hour.
    case vitalsQuarterHours
    /// Vitals by the hour, and the gaps in them.
    case vitalsHours
    /// What a browser is connected to, from the connection's end on. In memory only, and never stored.
    case browsersPlaces

    /// How long it is kept.
    public var time: Duration {
        switch self {
        case .connections, .contacts, .sessionDetails: Self.days(30)
        case .connectionMinutes, .sessionPrograms, .vitalsQuarterHours: Self.days(31)
        case .connectionHours, .sessions, .coverage, .vitalsHours: Self.days(365)
        case .vitalsMinutes: Self.days(2)
        case .browsersPlaces: .seconds(600)
        }
    }

    private static func days(_ count: Int64) -> Duration {
        .seconds(count * 86400)
    }
}
