// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One line of the activity timeline made from connections: its sentence, the time it shows, the bursts behind it, and
/// what makes it worth a look. `ConnectionTimeline` makes them.
///
/// It is not `Codable`, as its sentence is not. Printing it shows its time and bursts, never its sentence.
public struct ConnectionLine: Sendable, Hashable {
    /// What makes a line worth a look, which the timeline marks with its glyph and word (screen-spec, B3). Which lines
    /// are shown at 1× is the timeline's to decide (M2-11, from the screen spec).
    public enum Notice: Sendable, Hashable, CaseIterable {
        /// The first time Sight saw the subject contact the destination.
        case new
        /// Held, waiting for the person or answered with a way through.
        case held
        /// Stopped: by a scope, a rule or a pause, or held and then kept stopped.
        case stopped
    }

    /// The time the line shows: when its newest connection was first seen while a connection in it is open, so that
    /// a line that says what is going on now is dated by the latest of it; otherwise its first sighting (a held line's
    /// is the moment of the hold), the earliest of the bursts it joins.
    public let time: Date

    /// The line's words.
    public let sentence: Sentence

    /// The bursts behind it, in the order of their first sightings: one, or several that one line names together.
    public let bursts: [BurstID]

    /// What makes it worth a look, or `nil` when nothing does but its size, which the bursts carry.
    public let notice: Notice?

    /// Whether the line tells of what is connected now: "is connected to", "is talking to". One that was only last
    /// seen connected may be over, and a line worth a look tells of something else (`notice`).
    public let isGoingOn: Bool

    /// The addresses it counts, which the line opens to, or `nil` for a line that names what it is about.
    public let addresses: ConnectionAddresses?
}
