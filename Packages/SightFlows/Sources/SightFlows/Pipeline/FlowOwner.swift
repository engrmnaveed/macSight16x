// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Whose the row of a connection is: its actor, and the program by which a list says whether it is a browser's.
///
/// It is kept with every change that waits and with every connection that is remembered, so that a new list of browsers
/// is asked about each of them, though its first record was written long ago.
///
/// It is a value like any other, held as one word, since tens of thousands of changes can wait to be written. Those of
/// one connection share it, and so do the connections of a process that one answer was given for.
struct FlowOwner: Sendable {
    /// What is held once. Nothing in it changes, so it is shared freely.
    private final class Box: Sendable {
        let facts: Facts

        init(_ facts: Facts) {
            self.facts = facts
        }
    }

    private struct Facts: Sendable, Hashable {
        let actor: ActorKey
        let program: Program
    }

    private enum Program: Sendable, Hashable {
        /// The one the connection's session was recognized by.
        case ofSession(FlowRootProgram)
        /// The connection's own, outside every session.
        case own(FlowProgram)
    }

    private let box: Box

    /// Whom an attribution names.
    init(_ attribution: FlowAttribution) {
        box = Box(Facts(
            actor: attribution.actor.key,
            program: attribution.rootProgram.map { .ofSession($0) } ?? .own(attribution.program)
        ))
    }

    /// The program the connection's session was recognized by, or `nil` outside every session.
    var rootProgram: FlowRootProgram? {
        guard case let .ofSession(program) = box.facts.program else { return nil }
        return program
    }

    /// Whether a list says that the row is a browser's: by its session, or outside one by its own program and its
    /// actor. Of what only may be one it says no. Where a row went is forgotten by this, and it must then be gone from
    /// the store too, or the store refuses the row's later records; the other way round it leaves out what it has
    /// cleared. The store goes by the program on the row of the process, which is the same one where the store has a
    /// far end (`FlowProgram.covers(_:)`), and may know more of it.
    func isBrowsers(by list: BrowserList) -> Bool {
        switch box.facts.program {
        case let .ofSession(program): list.standing(of: program).isBrowser
        case let .own(program): BrowserRule.decision(for: program, of: box.facts.actor, in: list) == .browser
        }
    }

    /// Whether two are held as one.
    func isShared(with other: FlowOwner) -> Bool {
        box === other.box
    }
}

extension FlowOwner: Hashable {
    /// Whether two say the same.
    static func == (one: FlowOwner, other: FlowOwner) -> Bool {
        one.box === other.box || one.box.facts == other.box.facts
    }

    /// By what it says.
    func hash(into hasher: inout Hasher) {
        hasher.combine(box.facts)
    }
}

extension FlowOwner: RedactedPrinting {
    /// A fixed placeholder. An actor's key and a program hold paths.
    static let placeholder = "<owner>"
}
