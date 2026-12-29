// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// A session, by its root, and the program it was recognized by (`SessionRootProgram`), as the store keeps them. The
/// program decides whether the session is a browser's (`BrowserList.standing(of:)`).
///
/// It is a value like any other, held as one word: tens of thousands of changes can wait to be written, and those of
/// one session share what is known of its program.
public struct FlowRootProgram: Sendable {
    /// What is held once. Nothing in it changes, so it is shared freely.
    private final class Box: Sendable {
        let facts: Facts

        init(_ facts: Facts) {
            self.facts = facts
        }
    }

    private struct Facts: Sendable, Hashable {
        let session: SessionRoot
        let path: FlowFact<ObservedString>
        let signing: FlowFact<SigningIdentity>
        let isRuleKnown: Bool
    }

    private let box: Box

    /// Makes one from its parts. `isRuleKnown` is `false` only for a stored session whose row does not say by what
    /// kind of rule the agent was recognized (`recognizedBy`).
    public init(
        session: SessionRoot,
        path: FlowFact<ObservedString>,
        signing: FlowFact<SigningIdentity>,
        isRuleKnown: Bool = true
    ) {
        box = Box(Facts(session: session, path: path, signing: signing, isRuleKnown: isRuleKnown))
    }

    /// The program the session engine gives for a session.
    public init(_ program: SessionRootProgram, of session: SessionRoot) {
        self.init(session: session, path: FlowFact(program.path), signing: FlowFact(program.signing))
    }

    /// A session of whose program nothing is known.
    public static func notKnown(_ session: SessionRoot) -> FlowRootProgram {
        FlowRootProgram(.notKnown, of: session)
    }

    /// The session: its root process, its agent and the kind of rule that recognized it.
    public var session: SessionRoot {
        box.facts.session
    }

    /// The kind of rule that recognized the session's agent, which is what a reader may say of it. It is not known
    /// where the store's row holds a code for it that this version does not have. A session is always named by a rule,
    /// so `session` then has the weaker kind in its place.
    public var recognizedBy: FlowFact<MatchRule> {
        box.facts.isRuleKnown ? .known(session.rule) : .unknown(.notReported)
    }

    /// Where the program is. Untrusted.
    public var path: FlowFact<ObservedString> {
        box.facts.path
    }

    /// Who signed it.
    public var signing: FlowFact<SigningIdentity> {
        box.facts.signing
    }

    /// Whether anything is known of the program.
    public var isKnown: Bool {
        path.isKnown || signing.isKnown
    }

    /// The same session's program as far as this or another word about it knows it. Two of them never name two
    /// programs, but one may know less: an answer about a session the engine no longer keeps, or one from before the
    /// signature was read. Of two that say the same the other is given, so that one box is held for a session.
    func completed(by other: FlowRootProgram?) -> FlowRootProgram {
        guard let other, other.session == session else { return self }
        return self == other || other.known > known ? other : self
    }

    /// How many of the two facts are known.
    private var known: Int {
        (path.isKnown ? 1 : 0) + (signing.isKnown ? 1 : 0)
    }

    /// Whether two are held as one.
    func isShared(with other: FlowRootProgram) -> Bool {
        box === other.box
    }
}

extension FlowRootProgram: Hashable {
    /// Whether two say the same.
    public static func == (one: FlowRootProgram, other: FlowRootProgram) -> Bool {
        one.box === other.box || one.box.facts == other.box.facts
    }

    /// By what it says.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(box.facts)
    }
}

extension FlowRootProgram: RedactedPrinting {
    /// A fixed placeholder. The path and the signature are never printed.
    public static let placeholder = "<root program>"
}
