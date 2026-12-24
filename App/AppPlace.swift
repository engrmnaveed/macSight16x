// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Where Sight runs from (docs/engineering/views.md §17.2). What must be true tomorrow, such as opening at login,
/// asks here first.
enum AppPlace {
    /// Whether the app will still be in its place at the next login: it is not on a volume that can only be read, as
    /// the disk image it is downloaded in is, and as the hidden place is that macOS can run an app from when it was
    /// opened where it was downloaded (**Verify**). Where macOS does not say, the place counts as one that lasts.
    static var lasts: Bool {
        let values = try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        return values?.volumeIsReadOnly != true
    }
}
