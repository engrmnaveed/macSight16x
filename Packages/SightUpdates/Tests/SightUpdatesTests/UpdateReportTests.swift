// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates
import Sparkle
import Testing

/// Every reason the library has for offering nothing, and what Sight makes of it.
struct UpdateReportTests {
    private static let now = Date(timeIntervalSince1970: 1_773_309_720)

    /// A release in a list, as far as an answer needs it.
    private static let item = ListedRelease(version: "1.0.1", build: "4", firstMacOS: "27.0", lastMacOS: "26.4")

    /// What an answer makes of the release that the library names and of a newer one that the list itself has.
    private static func report(
        _ reason: SPUNoUpdateFoundReason?, _ item: ListedRelease?, listed: ListedRelease? = nil
    ) -> UpdateModel.Report {
        UpdateModel.Report(nothingOffered: reason, newest: item, listed: listed, date: now)
    }

    @Test(arguments: [SPUNoUpdateFoundReason.onLatestVersion, .onNewerThanLatestVersion])
    func `only the newest there is means that nothing newer was found`(reason: SPUNoUpdateFoundReason) {
        #expect(Self.report(reason, Self.item) == .nothingNewer(date: Self.now))
        // A list with no release in it at all.
        #expect(Self.report(reason, nil) == .nothingNewer(date: Self.now))
    }

    /// The library says so too where it keeps a newer one to itself: one that needs a version in between, one that is
    /// given out in steps, and one that is marked to be skipped.
    @Test(arguments: [SPUNoUpdateFoundReason.onLatestVersion, .onNewerThanLatestVersion])
    func `the library's word for the latest does not stand against the list`(reason: SPUNoUpdateFoundReason) throws {
        let release = try #require(UpdateRelease(version: "1.0.2", build: "5"))
        let listed = ListedRelease(version: "1.0.2", build: "5", firstMacOS: "27.0", lastMacOS: nil)
        for item in [Self.item, nil] {
            #expect(Self.report(reason, item, listed: listed) == .outOfReach(release, .notSaid, date: Self.now))
        }
        let nameless = ListedRelease(version: "one", build: "5", firstMacOS: nil, lastMacOS: nil)
        #expect(Self.report(reason, Self.item, listed: nameless) == .failed(.noAnswer))
    }

    @Test(arguments: [
        (SPUNoUpdateFoundReason.systemIsTooOld, UpdateObstacle.needsNewerMacOS(from: UpdateMacOS("27.0"))),
        (.systemIsTooNew, .needsOlderMacOS(upTo: UpdateMacOS("26.4"))),
        (.hardwareDoesNotSupportARM64, .needsAppleSilicon),
        (.unknown, .notSaid),
    ])
    func `every other reason names the newer release and what is in the way`(
        reason: SPUNoUpdateFoundReason, obstacle: UpdateObstacle
    ) throws {
        let release = try #require(UpdateRelease(version: "1.0.1", build: "4"))
        #expect(Self.report(reason, Self.item) == .outOfReach(release, obstacle, date: Self.now))
        // The one it names is the one whose reason it knows, whatever else is in the list.
        let listed = ListedRelease(version: "1.0.2", build: "5", firstMacOS: nil, lastMacOS: nil)
        #expect(Self.report(reason, Self.item, listed: listed) == .outOfReach(release, obstacle, date: Self.now))
    }

    /// A later release of the library may know more reasons than this one, and none of them means "up to date" by
    /// itself.
    @Test func `a reason that nobody knows yet is not taken for up to date`() throws {
        let release = try #require(UpdateRelease(version: "1.0.1", build: "4"))
        let reason = try #require(SPUNoUpdateFoundReason(rawValue: 99))
        #expect(Self.report(reason, Self.item) == .outOfReach(release, .notSaid, date: Self.now))
        #expect(Self.report(nil, Self.item) == .failed(.noAnswer))
    }

    @Test func `a release that can't be named is no answer`() {
        let nameless = ListedRelease(version: "one", build: "4", firstMacOS: "27.0", lastMacOS: nil)
        #expect(Self.report(.systemIsTooOld, nameless) == .failed(.noAnswer))
        #expect(Self.report(.systemIsTooOld, nil) == .failed(.noAnswer))
    }

    /// The library's error with nothing in it says nothing about what is out.
    @Test func `an error with no reason in it is no answer`() {
        let bare = NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue))
        #expect(UpdateModel.Report(nothingOffered: bare, listed: nil, date: Self.now) == .failed(.noAnswer))
        let reasoned = NSError(
            domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue),
            userInfo: [SPUNoUpdateFoundReasonKey: SPUNoUpdateFoundReason.onLatestVersion.rawValue]
        )
        let report = UpdateModel.Report(nothingOffered: reasoned, listed: nil, date: Self.now)
        #expect(report == .nothingNewer(date: Self.now))
    }
}
