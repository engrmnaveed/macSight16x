// SPDX-License-Identifier: Apache-2.0

import Foundation
import Sparkle

/// The library that updates the app: one release of Sparkle 2, linked by the app alone and never by the network filter
/// or the helper (docs/engineering/updates.md).
///
/// Linking this package makes no request and changes nothing. `SparkleUpdater` is the one place that makes an updater.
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
