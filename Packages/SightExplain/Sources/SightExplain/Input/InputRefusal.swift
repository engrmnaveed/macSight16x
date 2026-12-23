// SPDX-License-Identifier: Apache-2.0

/// Why an input was refused when it was made: the parts the caller gave contradict each other.
///
/// A refused input is never repaired, rounded or guessed at. The record that was meant is wrong, and the fix is in
/// the adapter that made it.
public enum InputRefusal: Error, Sendable, Hashable, CaseIterable {
    /// The name given is not the kind of name the subject's kind takes.
    case nameDoesNotFitKind
    /// A subject has a registry rule exactly when its name is a registry entry's.
    case ruleDoesNotMatchName
    /// Only an agent or a bot has a session.
    case sessionNotForKind
    /// A subject has a fact about its session's root exactly when it has a session.
    case sessionAndRootStateDisagree
    /// The name was given as tied to the address, but its source is one the program supplies (`NameBinding`).
    case nameIsClaimed
    /// The name was given as a claim, but its source ties it to the address (`NameBinding`).
    case nameIsBound
    /// A name was marked as one that may stand in for a hidden one, but only a TLS server name can be.
    case coverNotFromTLS
    /// A service the knowledge base matched was given with a host name the knowledge base does not give that match
    /// for: the match belongs to another host.
    case hostNotInMatch
    /// A knowledge base key or category that the policy does not read as a key. Both follow one rule, so this means
    /// the two rules have drifted apart.
    case keyNotAllowed
    /// A session's start or summary was given for a subject that has no session.
    case subjectHasNoSession
    /// A session's summary was given a ledger that counts something other than that session (`LedgerScope`).
    case ledgerOfAnotherSubject
    /// Access inherited "through" something that is not an app.
    case permissionNotThroughAnApp
    /// A connection was last seen before it was first seen.
    case lastSeenBeforeFirstSeen
    /// A fact is known where its coverage says there is none, or has no coverage where it says there is some
    /// (`Coverage.allows(_:)`).
    case factDisagreesWithCoverage
    /// A verdict's reason was given without the verdict.
    case reasonWithoutVerdict
    /// A connection of another account's program names a site: a service, a host or a name the program gave. Such a
    /// connection is recorded with its address alone (`../decisions.md` #62 a).
    case siteNamedForAnotherAccount
    /// A connection whose destination is an address alone, and whose far end is another address.
    case remoteDisagreesWithDestination
    /// A connection whose destination is not kept (`Destination.Naming.notKept`), given with something that is not kept
    /// either: a far end, a first contact, a name the program gave, a category or an owner (`../decisions.md` #98).
    case factGivenForDestinationNotKept
    /// A first contact for the Mac that is not one for the actor: what no program on the Mac has reached, the actor
    /// has not reached either.
    case macContactWithoutActorContact
    /// A count below zero.
    case negativeCount
    /// A length of time below zero.
    case negativeDuration
    /// A permission given as unused for less than a day: the pattern counts days ("hasn't in 90 days").
    case unusedForLessThanADay
    /// Held or stopped connections given as there, with none counted.
    case emptyCount
    /// A share that is not a number from 0 to 1.
    case shareOutOfRange
    /// More new services than services in a session's summary, both counted exactly.
    case moreNewServicesThanServices
}
