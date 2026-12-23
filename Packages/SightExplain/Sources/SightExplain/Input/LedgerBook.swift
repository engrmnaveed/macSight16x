// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A day's connections as a source tells of them, each change once, from the day's start on: what one ledger is made
/// from (`DestinationLedger`).
///
/// Nothing is ever taken out of a ledger, so where what was told before no longer holds, the source opens another book
/// and tells the day again from its start. It does so:
///
/// - at midnight, and when the person erases the activity, since the day then begins at another moment;
/// - when the Mac's time zone is another, on the same date too, and when its clock is set to another day, for the same
///   reason;
/// - when the list of browsers changes, since what was kept of a program's connections and what was not then changes
///   (`../decisions.md` #98);
/// - when it works out the times of what it has stored again, since a connection told of at one time and then at
///   another would be counted by both.
///
/// The last two leave the day's start as it is, so a book has an `edition`, which the source counts up.
public struct LedgerBook: Sendable, Hashable {
    /// When the day begins: at midnight, or when the person erased the activity if that was later
    /// (`CoveredTime.dayStart(midnight:erased:)`).
    public let start: Date

    /// Whether the day begins at the erase, and not at midnight: the day's sentences then say since when they speak
    /// (`LedgerSummary`).
    public let beganAtErase: Bool

    /// Which telling of the day it is. Two books of one start with two editions are two books.
    public let edition: UInt64

    /// The book of the day that began at `midnight`, or at the moment the person last `erased` the activity if that was
    /// later.
    public init(midnight: Date, erased: Date?, edition: UInt64) {
        start = CoveredTime.dayStart(midnight: midnight, erased: erased)
        beganAtErase = start > midnight
        self.edition = edition
    }
}

/// How far a book has been told: what a source is asked to go on from.
public struct LedgerPosition: Sendable, Hashable {
    /// The book.
    public let book: LedgerBook

    /// How far it was told, by the source's own count, which nothing but the source reads. Two marks of one book that
    /// are the same say that nothing was told between them.
    public let mark: UInt64
}
