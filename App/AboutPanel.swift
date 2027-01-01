// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain

/// Opens the system's standard About panel with the commit the build was made from in its version line (M1-27).
///
/// The only code that reads the build record from the app's Info.plist: the build number, and the two keys
/// `App/Info.plist` holds, filled in from build settings by `Scripts/build-app`. What the panel says of them is decided
/// by `AboutText.buildField`. A missing or unrecognized record leaves the system's version line alone.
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
    static func show(isDemo: Bool, bundle: Bundle = .main) {
        NSApplication.shared.orderFrontStandardAboutPanel(options: options(bundle: bundle, isDemo: isDemo))
    }

    /// The system draws and reads the demo notice as credits, independently of the build record.
    static func options(bundle: Bundle, isDemo: Bool) -> [NSApplication.AboutPanelOptionKey: Any] {
        let text = AboutText.buildField(
            buildNumber: bundle.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as? String,
            recordedCommit: bundle.object(forInfoDictionaryKey: commitKey) as? String,
            recordedModified: bundle.object(forInfoDictionaryKey: modifiedKey) as? String
        )
        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
        if let text {
            options[.version] = text
        }
        if isDemo {
            options[.credits] = NSAttributedString(string: StatusItemText.demoModeNotice)
        }
        return options
    }
}
