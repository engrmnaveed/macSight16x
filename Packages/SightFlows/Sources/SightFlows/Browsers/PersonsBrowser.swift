// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies one of the person's browsers as the store keeps it. The store mints it.
public struct PersonsBrowserID: Sendable, Hashable {
    /// The store's number for it.
    public let rawValue: Int64

    /// Wraps the store's number.
    public init(rawValue: Int64) {
        self.rawValue = rawValue
    }
}

/// An app that is on the list of browsers by the person's hand, as it is kept: they added it, or it was their default
/// browser (`../decisions.md` #185, #196).
public struct PersonsBrowser: Sendable, Hashable, Identifiable {
    /// Why it is kept.
    public enum Ground: Sendable, Hashable, CaseIterable {
        /// The person added it.
        case added
        /// Sight saw it as the default browser. It stays once another is.
        case defaultBrowser
    }

    /// Which one it is.
    public let id: PersonsBrowserID

    /// The app, as Sight last found it.
    public let app: BrowserApp

    /// Why it came to the list.
    public let ground: Ground

    /// When it came to the list, by the Mac's clock then.
    public let since: Date

    /// Makes one from what is stored of it.
    public init(id: PersonsBrowserID, app: BrowserApp, ground: Ground, since: Date) {
        self.id = id
        self.app = app
        self.ground = ground
        self.since = since
    }
}

extension PersonsBrowser.Ground: FlowCoded {
    /// 0 added by the person, 1 seen as the default browser.
    public var code: Int64 {
        switch self {
        case .added: 0
        case .defaultBrowser: 1
        }
    }
}
