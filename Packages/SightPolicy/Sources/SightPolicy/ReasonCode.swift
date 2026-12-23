// SPDX-License-Identifier: Apache-2.0

/// Why a connection got its verdict. Its sentence is `Sentence.reason(_:context:)` in `SightExplain` (M3-06).
///
/// The numbers are stored and sent to the filter, so they are stable: a code keeps its number for good, and a number
/// is never given to another code, even after its code is retired. Zero is never a code, so bytes left at zero never
/// read as one.
public enum ReasonCode: UInt8, Sendable, Codable, Hashable, CaseIterable {
    /// The actor is paused.
    case pausedActor = 1
    /// All agents are paused.
    case pausedAllAgents = 2
    /// A rule the person wrote decided.
    case rule = 3
    /// A time-boxed grant allowed it.
    case grant = 4
    /// Watch passes everything.
    case watch = 5
    /// The destination is in the actor's scope.
    case inScope = 6
    /// The destination is in scope only as "anywhere", and is new for the actor.
    case inScopeNew = 7
    /// The scope's Always ask list holds it.
    case alwaysAsk = 8
    /// The scope's Never list stops it.
    case never = 9
    /// Lockdown stops what no scope allows.
    case lockdown = 10
    /// The signals' score decided.
    case scored = 11
    /// The scope's setting for something new raised the verdict.
    case onNewFloor = 12
    /// The actor has no scope.
    case noScope = 13
    /// An enclosing agent's session gave a stricter verdict, or the same one by limits of its own.
    case outerSession = 14
    /// The remote address was not given, so the signals cannot be told and a missing fact must not lower the verdict.
    case destinationNotKnown = 15
    /// Another person's account on this Mac made it, so Sight only shows it. The number 16 belongs to the holds: a
    /// hold the person chose to keep stopped (policy-engine §6).
    case otherAccount = 17
}
