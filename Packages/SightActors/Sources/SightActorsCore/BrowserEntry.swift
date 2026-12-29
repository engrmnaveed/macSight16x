// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One browser on Sight's own list, or what shows web pages inside other apps, with the programs it runs.
///
/// There is no way to make one except reading a file (`BrowserCatalog`), so every entry has passed its rules.
public struct BrowserEntry: Sendable, Hashable {
    /// What an entry is.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// A browser a person uses.
        case browser
        /// What connects for the web pages shown inside other apps. Its signature is the same whichever app shows them,
        /// a browser or not, so it says that a far end is not kept and never that a browser connected.
        case webViews
    }

    /// The name shown for it. From the file: untrusted until the file is verified.
    public let name: ObservedString

    /// What it is.
    public let kind: Kind

    /// Its programs, 1 to `RegistryLimits.rules` of them: the app's own first, then its helpers. A browser's helpers
    /// connect for it and are signed under identifiers of their own.
    public let programs: [BrowserProgram]
}

/// One program of a listed browser, as the probe read it on a real install.
public struct BrowserProgram: Sendable, Hashable {
    /// The team that signs it, or `nil` for a program that is part of macOS.
    public let team: ObservedString?

    /// The identifier in its signature.
    public let signingIdentifier: ObservedString

    /// The names its file was read under, 1 to `RegistryLimits.rules` of them. They never make a match: they only say
    /// which programs whose signature is missing could be this one.
    public let fileNames: [ObservedString]
}
