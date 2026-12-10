// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a public suffix list was refused. Each case is fixed text and carries nothing from the file.
///
/// Any one of these refuses the whole list: no rule is ever dropped or repaired. A refused list gives no registrable
/// domains at all, never a guess from the last labels of a host (destinations.md §1.4).
public enum PublicSuffixRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// The file could not be read, so there is no list.
    case notRead
    /// The file is larger than `PublicSuffixLimits.fileBytes`.
    case tooLarge
    /// The bundled file's SHA-256 digest is not the one this version of Sight was built with.
    case digestMismatch
    /// The file starts with a byte order mark.
    case byteOrderMark
    /// A line is not UTF-8 text.
    case notUTF8
    /// A line has a control byte other than a tab: a carriage return, NUL, delete or another.
    case controlByte
    /// The file has more lines than `PublicSuffixLimits.lines`.
    case tooManyLines
    /// A line is longer than `PublicSuffixLimits.lineBytes`.
    case lineTooLong
    /// A line starts with a space or a tab but has more than whitespace on it, so where its rule starts is not clear.
    case indentedLine
    /// The four section markers are not each there once, in the order begin ICANN, end ICANN, begin private, end
    /// private.
    case sectionMarkers
    /// A rule is outside both sections.
    case ruleOutsideSection
    /// The file has more rules than `PublicSuffixLimits.rules`.
    case tooManyRules
    /// A rule has an ASCII capital letter.
    case upperCase
    /// A rule has an empty label: two dots in a row, or a dot first or last.
    case emptyLabel
    /// A rule has an ASCII byte other than lower-case letters, digits, `-`, `.`, a leading `!` and a leading `*`
    /// label.
    case byteNotAllowed
    /// A `*` is not the whole leftmost label, there is more than one, or it is the whole rule.
    case badWildcard
    /// A `!` is not first, comes with a `*`, or leaves less than one label once its leftmost label is removed.
    case badException
    /// A label is already in Punycode (`xn--`). The list writes such labels in Unicode.
    case punycodeInList
    /// A label is longer than `PublicSuffixLimits.labelBytes` once encoded.
    case labelTooLong
    /// A rule is longer than `PublicSuffixLimits.ruleBytes` once encoded.
    case ruleTooLong
    /// The same rule appears twice, in one section or across both, or as a rule and as an exception.
    case repeatedRule
    /// An exception has no wildcard rule above it in its own section.
    case exceptionWithoutWildcard
    /// An exception is under another exception, so which one prevails would depend on the reader.
    case nestedException
}
