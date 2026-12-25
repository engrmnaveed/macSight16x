// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// An agent's session started: who, in which project, and when (copy guide §3, Session start).
///
/// The project is `Observed`: where the working folder cannot be read there is none to name, and the sentence has a
/// form without one. It holds no `SentenceName`, which is made when a sentence is built. It is not `Codable`: it is
/// made again from the session records of M2-06.
public struct SessionStart: Sendable, Equatable {
    /// The agent that started working. It has a session.
    public let subject: Subject

    /// The name of the project it works in, as observed, or why Sight has none.
    public let project: Observed<ObservedString>

    /// When the session's root process started.
    public let start: Date

    /// Whether the session is known to have started at `start` to the second. Where nothing saw it start, that is
    /// worked out from the looks that found it (store.md §15.12). Its process can have run something else first, so the
    /// session may have started some seconds later, and later still where a gap lay in between. Whoever shows a
    /// start is to read this: of such a one neither the age in seconds nor the time with its seconds may be said. The
    /// two places that say either are Activity's line and its table at 4×.
    public let isToTheSecond: Bool

    /// Makes a session start, or refuses a subject that has no session.
    public init(
        subject: Subject,
        project: Observed<ObservedString>,
        start: Date,
        isToTheSecond: Bool
    ) throws(InputRefusal) {
        guard subject.session != nil else { throw .subjectHasNoSession }
        self.subject = subject
        self.project = project
        self.start = start
        self.isToTheSecond = isToTheSecond
    }
}

extension SessionStart: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<session start>"
}
