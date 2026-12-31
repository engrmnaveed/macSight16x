// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
@testable import SightUpdates
import Testing

/// Which copies have an address and a key, from what is built into them.
struct UpdateSourceTests {
    private static let key = Data(repeating: 7, count: 32).base64EncodedString()

    private static func info(_ address: Any?, _ key: Any?, version: String = "1.0.0") -> [String: Any] {
        var info: [String: Any] = ["CFBundleShortVersionString": version, "CFBundleVersion": "3"]
        info["SUFeedURL"] = address
        info["SUPublicEDKey"] = key
        return info
    }

    @Test func `a release has an address and a key`() throws {
        let info = Self.info("https://updates.example.com/list.xml", Self.key)
        #expect(UpdateSource(info: info)?.address.absoluteString == "https://updates.example.com/list.xml")
        #expect(UpdateSetup.host(info: info) == "updates.example.com")
        let setup = try #require(UpdateSetup(launch: .live, info: info, isInApplications: true))
        #expect(setup.mayAsk)
        #expect(setup.running == UpdateRelease(version: "1.0.0", build: "3"))
    }

    /// Everything else asks nobody. What stands there today is a setting that was left empty.
    @Test func `anything else in their places counts as none`() {
        let address = "https://updates.example.com/list.xml"
        let wrong: [(Any?, Any?)] = [
            (nil, nil), ("", ""), (address, nil), (nil, Self.key), (address, ""), (address, "AAAA"), (address, 7),
            (address, "not a key"), (address, Data(count: 33).base64EncodedString()), ("", Self.key), (7, Self.key),
            ("http://updates.example.com/list.xml", Self.key), ("https:///list.xml", Self.key),
            ("https:updates.example.com", Self.key), ("file:///list.xml", Self.key), ("updates.example.com", Self.key),
            ("https://name:word@updates.example.com/list.xml", Self.key), ("$(NOT_FILLED_IN)", Self.key),
        ]
        for (address, key) in wrong {
            let info = Self.info(address, key)
            #expect(UpdateSource(info: info) == nil)
            #expect(UpdateSetup.host(info: info) == nil)
            let setup = UpdateSetup(launch: .live, info: info, isInApplications: true)
            #expect(setup?.limit == .builtFromSource)
        }
    }

    @Test func `a copy whose version can't be read has no updates`() {
        let info = Self.info("https://updates.example.com/list.xml", Self.key, version: "one")
        #expect(UpdateSetup(launch: .live, info: info, isInApplications: true) == nil)
        #expect(UpdateSetup(launch: .live, info: [:], isInApplications: true) == nil)
    }

    /// The app's file as it stands in this repository, which is what a copy built from source gets.
    @MainActor
    @Test func `a copy built from this source has neither`() throws {
        #expect(try UpdateSource(info: MadeUpApp.appInfo()) == nil)
        #expect(SparkleUpdater(storage: MemoryStorage()) == nil)
    }

    /// What a newer version needs is compared with it.
    @Test func `the setup has the macOS that this Mac runs`() throws {
        let info = Self.info("https://updates.example.com/list.xml", Self.key)
        let setup = try #require(UpdateSetup(launch: .live, info: info, isInApplications: true))
        #expect(setup.macOS == UpdateMacOS(ProcessInfo.processInfo.operatingSystemVersion))
    }
}
