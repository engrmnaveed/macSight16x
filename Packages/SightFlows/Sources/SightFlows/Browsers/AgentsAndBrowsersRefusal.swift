// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why an agent registry and a list of browsers are not used together, or a new registry is not used at all. Each case
/// is fixed text and carries nothing from either.
public enum AgentsAndBrowsersRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// The list from elsewhere than the registry holds more signatures than `AgentsAndBrowsers.browserLimit`.
    case tooManyBrowsers
    /// A team, an identifier or a program's name on that list is longer than `AgentsAndBrowsers.textLimit`.
    case browserTextTooLong
    /// A signature rule of an entry that starts sessions names a listed browser.
    case sharedSignature
    /// A path rule of an entry that starts sessions has the file name of a listed browser's program. The two may be
    /// different programs: the list does not say where a browser's program is, so this is as much as can be asked.
    case sharedProgramName
    /// A refreshed registry is in use, and the choice offered holds none: the bundled copy, or no copy at all. The
    /// choice's own outcome says why.
    case notRefreshed
    /// The choice was made from an older record of files used than the pair's, so what it holds may be older than what
    /// was used since. Choosing again with the pair's own record settles it.
    case olderRecord
}
