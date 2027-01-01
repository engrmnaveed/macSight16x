// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightExplain
import SightNet
import SightPresentation
import SightUI

@MainActor
extension HelpFacts {
    /// What is so of this copy of the app, for its help (docs/engineering/views.md §21.1).
    ///
    /// The same in demo mode: the help is about the copy on this Mac, and never about the sample day. So a part that
    /// demo mode alone has is not in it. Whoever brings live mode one of the parts that are missing here says so here.
    ///
    /// The host identifies a release even when the update setup says it has to move first.
    static func ofTheApp(updateHost: String?, updateLimit: UpdateLimit?) -> HelpFacts {
        HelpFacts(
            looks: Looks(connections: .sampling, processes: .sampling, whileAPageIsOpen: .seconds(1)),
            // Neither was tried on a Mac yet (sampling.md §8).
            hasTriedProxiesAndVPNs: false,
            showsNow: MainSection.now.isBuilt,
            hasFirstRun: FirstRunModel.isTrueOfLiveMode,
            updates: updateHost.flatMap { Updates(host: $0, mustMove: updateLimit == .notInApplications) },
            hasPrivacyAndData: SettingsTab.shown(isDemo: false).contains(.privacyAndData),
            // Settings has no Advanced yet (M6-03).
            canUninstall: false,
            meter: .ofTheMenuBar
        )
    }
}
