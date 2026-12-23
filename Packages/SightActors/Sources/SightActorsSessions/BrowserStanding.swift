// SPDX-License-Identifier: Apache-2.0

/// Whether a program is on the list of browsers (`../decisions.md` #98), and what put it there, as the rule for
/// possible agents reads it (actors-and-agents §5). The rule treats both kinds of browser alike.
public enum BrowserStanding: Sendable, Hashable, CaseIterable {
    /// It is on neither part of the list.
    case notABrowser

    /// The registry lists it as a browser, by a signature that verifies.
    case inTheRegistry

    /// It is there only because it is registered to open web links, which any app can say of itself.
    case opensWebLinks

    /// Whether it is on the list, whatever put it there.
    public var isBrowser: Bool {
        self != .notABrowser
    }
}
