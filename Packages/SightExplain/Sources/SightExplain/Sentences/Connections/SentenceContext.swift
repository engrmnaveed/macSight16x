// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a template needs besides its input to make a sentence: the names an observed name must not pass for, the public
/// suffix list a host is cut by, and the formatter numbers and times go through.
///
/// Names are made when a sentence is built, never stored (`SentenceName`), so a sentence takes these as they are
/// at that moment: a registry update changes how the next sentence reads, never a sentence already made.
public struct SentenceContext: Sendable {
    /// The names an observed name is marked against (`SentenceName.init(observed:reserved:)`).
    public let reserved: ReservedNames

    /// The list a long host is cut by, never inside its registrable domain (`SentenceName.init(host:suffixes:)`), and
    /// by which a host that is not a name a person could tell an owner by is told apart.
    public let suffixes: PublicSuffixList

    /// The formatter every size, count and time goes through, with the person's settings.
    public let formatter: SightFormatter

    /// Makes a context.
    public init(reserved: ReservedNames, suffixes: PublicSuffixList, formatter: SightFormatter) {
        self.reserved = reserved
        self.suffixes = suffixes
        self.formatter = formatter
    }
}
