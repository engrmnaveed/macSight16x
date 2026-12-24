// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Whose the row of a connection is: its actor, and in a session the program the session was recognized by.
///
/// It is kept with every change that waits and with every connection that is remembered, so that a new list of browsers
/// is asked about each of them, though its first record was written long ago.
struct FlowOwner: Sendable, Hashable {
    /// The actor.
    let actor: ActorKey

    /// The program the connection's session was recognized by, or `nil` outside every session.
    let rootProgram: FlowRootProgram?

    /// Whom an attribution names.
    init(_ attribution: FlowAttribution) {
        actor = attribution.actor.key
        rootProgram = attribution.rootProgram
    }

    /// Whether a list says that the row is a browser's: by its session, or outside one by its actor. Of what only may
    /// be one it says no. Where a row went is forgotten by this, and it must then be gone from the store too, or the
    /// store refuses the row's later records; the other way round it leaves out what it has cleared. The connection's
    /// own program is not asked about, which the store does by itself.
    func isBrowsers(by list: BrowserList) -> Bool {
        rootProgram.map { list.standing(of: $0).isBrowser } ?? list.holds(actor)
    }
}

extension FlowOwner: RedactedPrinting {
    /// A fixed placeholder. An actor's key can hold a path.
    static let placeholder = "<owner>"
}
