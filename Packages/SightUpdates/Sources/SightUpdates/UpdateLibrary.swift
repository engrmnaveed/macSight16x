// SPDX-License-Identifier: Apache-2.0

import Foundation
import Sparkle

/// The library that updates the app: one release of Sparkle 2, linked by the app alone and never by the network filter
/// or the helper (docs/engineering/updates.md).
///
/// Nothing here makes or starts an updater yet, so linking this package makes no request and changes nothing.
enum UpdateLibrary {
    /// The bundle the library was loaded from, inside the app.
    static var bundle: Bundle {
        Bundle(for: SPUUpdater.self)
    }

    /// The release of the library, as its own bundle states it. `nil` when the bundle states none.
    static var release: String? {
        bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }
}
