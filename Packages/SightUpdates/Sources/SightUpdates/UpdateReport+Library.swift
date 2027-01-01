// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
import Sparkle

extension UpdateConversation {
    /// A release that the library found, with what it waits to hear.
    struct Found {
        /// The version and the build number, as the list has them.
        let version: String
        let build: String
        /// What changed, where the list has it as plain text.
        let notes: String?
        /// Whether it can only be read about, and not fetched.
        let isOnlyNews: Bool
        /// Whether its installation has begun already, in an earlier run.
        let isReady: Bool
        let reply: (SPUUserUpdateChoice) -> Void
    }
}

/// A release in the list of versions, as it is written there.
struct ListedRelease {
    let version: String
    let build: String
    /// The first macOS it runs on, and the last.
    let firstMacOS: String?
    let lastMacOS: String?

    /// The release, or `nil` where its version or its build number is none of Sight's.
    var release: UpdateRelease? {
        UpdateRelease(version: version, build: build)
    }
}

extension ListedRelease {
    init(_ item: SUAppcastItem) {
        self.init(
            version: item.displayVersionString, build: item.versionString,
            firstMacOS: item.minimumSystemVersion, lastMacOS: item.maximumSystemVersion
        )
    }

    /// The newest release in a list, where it is newer than this build, whatever it needs. Build numbers are compared
    /// as the library does.
    static func newest(in list: SUAppcast, above build: String) -> ListedRelease? {
        func isNewer(_ one: String, than other: String) -> Bool {
            SUStandardVersionComparator.default.compareVersion(one, toVersion: other) == .orderedDescending
        }
        return forEverybody(in: list)
            .filter { isNewer($0.build, than: build) }
            .max { isNewer($1.build, than: $0.build) }
    }

    /// The newest release in a list that can be named, whichever runs here. It says how old the list is
    /// (docs/engineering/updates.md §4.4).
    static func newestNamed(in list: SUAppcast) -> UpdateRelease? {
        forEverybody(in: list).compactMap(\.release).max { $1.isNewer(than: $0) }
    }

    /// The releases that count: one that is for another system or on a channel is not for everybody.
    private static func forEverybody(in list: SUAppcast) -> [ListedRelease] {
        list.items.filter { $0.channel == nil && $0.isMacOsUpdate }.map { ListedRelease($0) }
    }
}

extension UpdateModel.Report {
    /// What it means that the library has nothing to offer. It says so with an error, also when a newer release is out
    /// that this copy can't take. For some of those it gives the reason and the release. For the others it says that
    /// the running one is the latest, which `listed` contradicts: the newest release of the whole list, where that is
    /// newer than the running one.
    init(nothingOffered error: any Error, listed: ListedRelease?, date: Date) {
        let info = (error as NSError).userInfo
        let newest = (info[SPULatestAppcastItemFoundKey] as? SUAppcastItem).map { ListedRelease($0) }
        let reason = (info[SPUNoUpdateFoundReasonKey] as? NSNumber).flatMap {
            SPUNoUpdateFoundReason(rawValue: $0.int32Value)
        }
        self.init(nothingOffered: reason, newest: newest, listed: listed, date: date)
    }

    /// Nothing newer is out only where the library says so and the list has nothing else. In every other case
    /// something is, so it needs a release that can be named; without one, or with no reason at all, the check has no
    /// answer.
    init(nothingOffered reason: SPUNoUpdateFoundReason?, newest: ListedRelease?, listed: ListedRelease?, date: Date) {
        let isLatest = reason == .onLatestVersion || reason == .onNewerThanLatestVersion
        let named = isLatest ? listed : newest
        if isLatest, named == nil {
            self = .nothingNewer(date: date)
        } else if let reason, let named, let release = named.release {
            self = .outOfReach(release, UpdateObstacle(reason, of: named), date: date)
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
