// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain

/// Opens the system's standard About panel with the commit the build was made from in its version line (M1-27).
///
/// The only code that reads the build record from the app's Info.plist: the build number, and the two keys
/// `App/Info.plist` holds, filled in from build settings by `Scripts/build-app`. What the panel says of them is decided
/// by `AboutText.buildField`; a build made without the record, or with a record of another shape, opens the panel with
/// no options, as the system's own About item does.
///
/// The line that says whose Sight is has no text here either: the panel shows the app's own
/// `NSHumanReadableCopyright` from its Info.plist, and no such line in a build without that key (M6-18).
@MainActor
enum AboutPanel {
    /// The Info.plist key that holds the commit's short hash.
    private static let commitKey = "SightBuildCommit"

    /// The Info.plist key that holds `1` when tracked files differed from that commit.
    private static let modifiedKey = "SightBuildModified"

    /// Brings the About panel to the front.
    static func show(bundle: Bundle = .main) {
        NSApplication.shared.orderFrontStandardAboutPanel(options: options(bundle: bundle))
    }

    /// The panel's options: its version line's build part, when the build recorded a commit.
    static func options(bundle: Bundle) -> [NSApplication.AboutPanelOptionKey: Any] {
        let text = AboutText.buildField(
            buildNumber: bundle.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as? String,
            recordedCommit: bundle.object(forInfoDictionaryKey: commitKey) as? String,
            recordedModified: bundle.object(forInfoDictionaryKey: modifiedKey) as? String
        )
        guard let text else { return [:] }
        return [.version: text]
    }
}
