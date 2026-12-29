// SPDX-License-Identifier: Apache-2.0

/// Whether a program is on the list of browsers (`../decisions.md` #98), and what put it there, as the rule for
/// possible agents reads it (actors-and-agents §5). The rule treats both kinds of browser alike.
public enum BrowserStanding: Sendable, Hashable, CaseIterable {
    /// It is on neither part of the list.
    case notABrowser

    /// Its signature verifies and is a listed one.
    case listedBySignature

    /// It is in the person's default browser or in an app they added to the list.
    case inListedApp

    /// Whether it is on the list, whatever put it there.
    public var isBrowser: Bool {
        self != .notABrowser
    }
}
