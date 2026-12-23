// SPDX-License-Identifier: Apache-2.0

/// Why a filter, or a connection, gives no capture scope: the first reason met reading the filter from the left. The
/// words shown for each reason are proposals, listed in filter-language.md §12.5.
public struct CaptureScopeRefusal: Error, Sendable, Hashable {
    /// Why. It carries no text from the filter.
    public enum Reason: Sendable, Hashable {
        /// The filter picks packets of a recording, not connections.
        case notConnections
        /// The filter says nothing of who to record, so it would record everyone.
        case nobodyNamed
        /// `not` before an actor or a session: everyone but them.
        case everyoneExcept
        /// `or` between who to record and where they connect.
        case whoOrWhere
        /// A key whose answer is known only after a connection starts, can change after that (`verdict:`, `rule:`), or
        /// is never settled by its record.
        case knownLater(FilterKey)
        /// Plain text.
        case plainText
        /// `process:`, a name its program chose.
        case programsOwnName
        /// `pid:`, a number macOS gives to another program later.
        case reusedNumber
        /// `*` in an actor or a session.
        case wildcard(FilterKey)
        /// An actor the registry has no entry for by that identifier, with the one whose entry has that name.
        case unknownActor(suggestion: CaptureActorID?)
        /// No running session is known to have that project's name.
        case unknownSession
        /// An actor or a session Sight recognizes only by where a file is.
        case notVerified
        /// A browser. A recording never says where a person browses.
        case browser
        /// An app or another program that is no agent's or bot's.
        case notAnAgent
        /// Known to be another person's on this Mac, one they started with `sudo` included.
        case anotherAccount
        /// Whether an agent or a bot made it is not known.
        case notKnown
        /// Nobody is all the actors and sessions the filter asks for at once.
        case nobodyInCommon
    }

    /// Why.
    public let reason: Reason

    /// The terms the reason is about, counted from 0 in the order they are written: `Filter.range(ofTerms:in:)` finds
    /// them in the text. Empty when there is no filter, or nothing in it.
    public let terms: Range<Int>

    /// For `knownLater`, the scope the filter gives with every part that holds such a term left out, if it gives one.
    /// It records more than the filter picks: it is for the person to choose, by its own text, and never taken for
    /// them.
    public let offer: CaptureScope?

    init(_ reason: Reason, terms: Range<Int>, offer: CaptureScope? = nil) {
        self.reason = reason
        self.terms = terms
        self.offer = offer
    }
}
