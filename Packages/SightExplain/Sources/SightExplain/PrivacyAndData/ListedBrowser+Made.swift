// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightFlows

public extension ListedBrowser {
    /// The list as it was made for this Mac, as Settings needs it. `clearing` is how far Sight is with clearing by it,
    /// or `nil` once that is done. It is said of the apps that came to the list as it was made, and of no other: of
    /// those nothing was kept.
    ///
    /// An entry of Sight's own list is called as `Name(_:)` says, and by nothing else. So what shows web pages inside
    /// other apps is never called a browser.
    static func list(_ made: MadeBrowserList, clearing: Clearing? = nil) -> [ListedBrowser] {
        // An app has the store's number, which begins at 1. The entries, which have none, are counted down from there.
        let own = made.entries.enumerated().map { index, entry in
            ListedBrowser(id: Key(-Int64(index)), name: Name(entry), reason: .ownList)
        }
        return own + made.apps.map { listed in
            ListedBrowser(
                id: Key(listed.id.rawValue),
                name: .app(listed.app.name),
                reason: Reason(listed.reason),
                clearing: listed.isNew ? clearing : nil,
                place: listed.app.place,
                isMissing: listed.isMissing
            )
        }
    }
}

private extension ListedBrowser.Reason {
    init(_ reason: MadeBrowserList.Reason) {
        self = switch reason {
        case .isDefault: .isDefault
        case .wasDefault: .wasDefault
        case .added: .added
        }
    }
}
