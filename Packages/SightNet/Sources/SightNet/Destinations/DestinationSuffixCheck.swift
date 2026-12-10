// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Whether a knowledge base's domains were checked against the public suffix list when it was read.
///
/// A list that was refused or not read never passes as "not a suffix": the domains it could not check are kept, so
/// that services are still named, but every match is then treated as shared, which never widens what a scope reaches
/// (destinations.md §6.5). The app says so in one diagnostics line.
public enum DestinationSuffixCheck: Sendable, Hashable, PubliclyLoggable {
    /// Every domain was checked: none is a public suffix or has one beneath it, and no shared domain is a suffix of
    /// the ICANN section.
    case checked
    /// The public suffix list was refused or not read, so no domain could be checked.
    case notChecked(PublicSuffixRefusal)
}
