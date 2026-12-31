// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightActorsCore
import SightActorsSessions
import SightCore
import SightSamplingLive

/// Asks macOS about the apps on this Mac, for the list of browsers: which one opens web links, and where the copies of
/// a listed browser are (docs/engineering/store.md §19).
///
/// The recording parts ask at start and on changes, and check the default each minute, on wake and on request
/// (docs/engineering/architecture.md §17). This never asks for a list of installed apps and logs nothing.
struct MacApps: InstalledApps {
    private let reader = LiveAppReader()

    /// The app that macOS opens a page of the web with. No page is opened, and the address is never asked for.
    @concurrent
    func defaultBrowser() async -> DefaultBrowser {
        let link = URL(string: "https://example.com")
        return await reader.defaultBrowser(named: link.flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) })
    }

    @concurrent
    func copies(of identifier: ObservedString) async -> [InstalledApp] {
        guard !identifier.isTruncated else { return [] }
        var copies: [InstalledApp] = []
        for url in NSWorkspace.shared.urlsForApplications(withBundleIdentifier: identifier.untrusted) {
            if let app = await reader.app(at: url) {
                copies.append(app)
            }
        }
        return copies
    }

    @concurrent
    func currentApp(at place: ObservedString) async -> InstalledApp? {
        await reader.currentApp(at: place)
    }
}
