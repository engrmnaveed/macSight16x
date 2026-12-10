// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why bytes were refused as a decision table. Each case names the rule that failed and carries nothing from the
/// bytes, so it can be logged in the clear. The filter keeps its last good table when a new one is refused.
public enum TableRefusal: Error, Sendable, Hashable, PubliclyLoggable {
    // MARK: Size and header

    /// More than `TableLimits.totalBytes`. Checked before anything else.
    case tooLarge
    /// Fewer bytes than the header and the directory need, or a read past the end.
    case truncated
    /// The first four bytes are not the table's mark.
    case notATable
    /// A format version this code does not read yet.
    case newerVersion
    /// A format version below 1.
    case versionNotSupported
    /// The header does not say it is `TableLimits.headerBytes` long.
    case headerLengthWrong
    /// The header's total length is not the number of bytes given.
    case totalLengthWrong
    /// The checksum of the bytes after the header's checksum field does not match.
    case checksumMismatch
    /// The header does not list exactly the sections of this version.
    case sectionCountWrong
    /// The header's mode or a timeout verdict is not one this version knows, or it sets a flag bit this version does
    /// not define.
    case headerValueUnknown
    /// A byte the header leaves unused is not zero.
    case headerPaddingNotZero
    /// The thresholds or hold times break `PolicySettings`' rules.
    case settingsNotValid

    // MARK: Directory

    /// A section is missing, repeated, unknown or out of order.
    case sectionOutOfOrder(TableSection)
    /// A section's record size is not this version's.
    case recordSizeWrong(TableSection)
    /// A section does not start where the one before it ends: a gap or an overlap.
    case sectionNotContiguous(TableSection)
    /// A section holds more records than its cap.
    case tooManyRecords(TableSection)
    /// A section runs past the end of the table.
    case sectionPastEnd(TableSection)
    /// The sections end before the table does.
    case bytesAfterSections

    // MARK: Records

    /// A byte that names a kind, a verdict, a mode or another fixed value names none this version knows, or a flag
    /// bit this version does not define is set.
    case unknownValue(TableSection)
    /// A padding byte, or a field the record's kind does not use, is not zero.
    case paddingNotZero(TableSection)
    /// A string of the pool is cut, empty, of an unknown kind, or breaks the rule for its kind.
    case stringNotValid
    /// A section's records are not in strictly ascending order: out of order, or the same record twice.
    case recordsOutOfOrder(TableSection)
    /// A record refers to a string, an actor or a service that is not there, or is of the wrong kind or form.
    case referenceNotValid(TableSection)
    /// A string or a service that no record refers to.
    case notReferenced(TableSection)
    /// A block of addresses whose prefix has bits set past its length, is longer than its family, or is not in its
    /// one form; or an address that is not in its one form.
    case addressNotValid(TableSection)
    /// A port range whose lowest port is above its highest.
    case portsNotValid(TableSection)
    /// An entry's verdict, or what it may match on, is not its list's or its rule's.
    case entryNotOfItsList(TableSection)
    /// The scopes' and rules' entry counts do not add up to the entry sections.
    case entryCountsWrong
    /// A scope for a project whose owner is not an agent, or a scope from the registry that is not of its form.
    case scopeNotValid
    /// A grant that does not end after it starts, lasts longer than `Grant.longest`, or is for a session but names
    /// none.
    case grantNotValid
    /// A session that lists more enclosing sessions than `TableLimits.sessionsInChain`, lists itself or one enclosing
    /// session twice, or says sessions were left out while listing fewer than `TableLimits.sessionsInChain`.
    case sessionNotValid
    /// A rule whose entries are not what its destination names: of another kind or number, or with another direction
    /// or port range.
    case ruleNotOfItsTarget
    /// The header says the public suffix list was not known, yet an entry that lets flows through is on a domain.
    case passingDomainWithSuffixListNotKnown
    /// Two scopes, two rules or two grants with one identifier.
    case repeatedIdentifier(TableSection)
    /// The bytes pass every check, yet encoding what they hold gives other bytes. A backstop: every rule above should
    /// refuse such bytes first.
    case notCanonical
}
