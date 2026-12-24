// SPDX-License-Identifier: Apache-2.0

/// Why an entry of the ledger was refused when it was made: the parts the caller gave contradict each other, or say
/// more than an entry may hold.
///
/// A refused entry is never repaired, rounded or guessed at, as for `InputRefusal`: the reading that was meant is
/// wrong, and the fix is in the code that made it.
public enum LedgerRefusal: Error, Sendable, Hashable, CaseIterable {
    /// An entry with no connection.
    case noConnection
    /// A count below zero, or a part listed with no connection of its own.
    case countNotPositive
    /// Parts that do not add up to the entry's connections: its users, its hosts, a host's addresses or its decisions;
    /// more open connections, first contacts or connections of unknown direction than connections; or more users that
    /// have one open now than open connections.
    case countsDisagree
    /// A name, an address, a user or a hold's outcome listed twice.
    case listedTwice
    /// A name a program only claimed was given with the destination: it is not where the connections went.
    case claimGiven
    /// A service was given with one host in its naming. The hosts of an entry are listed apart (`LedgerHosts`).
    case hostGivenWithService
    /// What is held only of a place that is kept (`LedgerEntry.Kept`, a category, an owner) was given for one that is
    /// not (`../decisions.md` #98), or `LedgerEntry.Kept` was left out for one that is.
    case keptDisagreesWithDestination
    /// A host or an address is listed that is not where the destination says the connections went.
    case hostNotOfDestination
    /// An entry of another account's connections names a site or a user (`../decisions.md` #62 a).
    case namedForAnotherAccount
    /// A lower bound of zero, which says nothing: the amount is not known.
    case leastOfNothing
    /// An exact amount, or an exact count of places, of connections that may not be all there were.
    case exactOfSome
    /// A first contact for this Mac where every actor had contacted the place before, or one noted where no actor's
    /// was a first.
    case firstContactsDisagree
    /// A time that is not a number, a last activity before the first sighting, or a user, a host or a first contact
    /// outside the two, or a user last seen before it was first seen.
    case timesDisagree
}
