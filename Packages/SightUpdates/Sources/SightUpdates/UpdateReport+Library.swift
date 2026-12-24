// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
import Sparkle

/// The newest release in the list of versions, as it is written there.
struct ListedRelease {
    let version: String
    let build: String
    /// The first macOS it runs on, and the last.
    let firstMacOS: String?
    let lastMacOS: String?
}

extension UpdateModel.Report {
    /// What it means that the library has nothing to offer. It says so with an error, also when a newer release is out
    /// that this Mac can't take, and gives the reason and that release with it.
    init(nothingOffered error: any Error, date: Date) {
        let info = (error as NSError).userInfo
        let newest = (info[SPULatestAppcastItemFoundKey] as? SUAppcastItem).map {
            ListedRelease(
                version: $0.displayVersionString, build: $0.versionString,
                firstMacOS: $0.minimumSystemVersion, lastMacOS: $0.maximumSystemVersion
            )
        }
        let reason = (info[SPUNoUpdateFoundReasonKey] as? NSNumber).flatMap {
            SPUNoUpdateFoundReason(rawValue: $0.int32Value)
        }
        self.init(nothingOffered: reason, newest: newest, date: date)
    }

    /// Only a reason that says so means that nothing newer is out. Any other means that something is, so it needs a
    /// release that can be named; without one, or with no reason at all, the check has no answer.
    init(nothingOffered reason: SPUNoUpdateFoundReason?, newest: ListedRelease?, date: Date) {
        if reason == .onLatestVersion || reason == .onNewerThanLatestVersion {
            self = .nothingNewer(date: date)
        } else if let reason, let newest, let release = UpdateRelease(version: newest.version, build: newest.build) {
            self = .outOfReach(release, UpdateObstacle(reason, of: newest), date: date)
        } else {
            self = .failed(.noAnswer)
        }
    }
}

private extension UpdateObstacle {
    /// What is in the way, by the library's reason.
    init(_ reason: SPUNoUpdateFoundReason, of release: ListedRelease) {
        self = switch reason {
        case .systemIsTooOld: .needsNewerMacOS(from: release.firstMacOS.flatMap { UpdateMacOS($0) })
        case .systemIsTooNew: .needsOlderMacOS(upTo: release.lastMacOS.flatMap { UpdateMacOS($0) })
        case .hardwareDoesNotSupportARM64: .needsAppleSilicon
        case .unknown, .onLatestVersion, .onNewerThanLatestVersion: .notSaid
        @unknown default: .notSaid
        }
    }
}
