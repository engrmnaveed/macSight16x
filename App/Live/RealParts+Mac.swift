// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightExplain
import SightNet
import SightPresentation
import SightSampling
import SightSamplingLive
import SightStore

extension LiveBrowsers {
    convenience init(_ owner: LiveWiring<RealParts>) {
        self.init(owner, read: { await LiveAppReader().app(at: $0) })
    }
}

extension RealParts {
    /// The only assembly that can look at this Mac. Nothing at launch calls it yet.
    @MainActor static func live(_ wiring: VitalsWiring) -> RealParts? {
        forLive(wiring) {
            let folder = FileManager.default.homeDirectoryForCurrentUser
            guard let home = ProjectRule(home: folder.path(percentEncoded: false)),
                  let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return nil }
            return RealParts(
                location: {
                    let support = try FileManager.default.url(
                        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false
                    )
                    return VitalsWiring.storeLocation(inApplicationSupport: support)
                },
                build: build, home: home, person: LiveProcessReader.currentUserID,
                makeSampler: { .live() }, apps: MacApps(), files: { (bytes("agents"), bytes("browsers")) },
                classifier: {
                    DestinationClassifier(.listingNothing(suffixes: ActivityContext.bundled().sentences.suffixes))
                },
                vitals: wiring.provider, history: wiring.history, clock: LiveSamplingClock()
            )
        }
    }

    private static func bytes(_ name: String) -> [UInt8] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = FileManager.default.contents(atPath: url.path(percentEncoded: false)) else { return [] }
        return Array(data)
    }
}
