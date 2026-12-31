// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPresentation
import SightUI

@MainActor
extension HelpFacts {
    /// What is so of this copy of the app, for its help (docs/engineering/views.md §21.1).
    ///
    /// The same in demo mode: the help is about the copy on this Mac, and never about the sample day. So a part that
    /// demo mode alone has is not in it. Whoever brings live mode one of the parts that are missing here says so here.
    ///
    /// - Parameter updateHost: The server that the copy asks for updates, or `nil` for one that asks nobody.
    static func ofTheApp(updateHost: String?) -> HelpFacts {
        HelpFacts(
            // Nothing in the app looks at connections yet (M6-14).
            looks: nil,
            // Neither was tried on a Mac yet (sampling.md §8).
            hasTriedProxiesAndVPNs: false,
            showsNow: MainSection.now.isBuilt,
            hasFirstRun: FirstRunModel.isTrueOfLiveMode,
            updates: updateHost.flatMap(HelpFacts.Updates.init(host:)),
            hasPrivacyAndData: SettingsTab.shown(isDemo: false).contains(.privacyAndData),
            // Settings has no Advanced yet (M6-03).
            canUninstall: false,
            meter: .ofTheMenuBar
        )
    }
}
