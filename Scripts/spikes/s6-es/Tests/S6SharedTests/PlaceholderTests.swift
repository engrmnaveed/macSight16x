// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// The constants the spike's plan does not give: the placeholders, held empty until someone fills one in from a real
/// install on the test Mac (each is marked **Verify** in the source and listed in the spike's README), and the watch
/// list's paths, held to the ones their sources name. Changing one means changing the test here in the same change, so
/// that it is never done by accident; the fixed places of the watch list never change.
struct PlaceholderTests {
    @Test func `no browser signature is filled in yet`() {
        #expect(BrowserSigning.all.allSatisfy { $0.signature == nil })
        #expect(BrowserSigning.all.map(\.bucket) == [.safari, .chrome, .firefox])
    }

    /// A browser is its signing identifier with its signer, never the identifier alone: Safari's signer is the
    /// platform, and each other browser's is its team. This holds the shape for when the placeholders are filled in.
    @Test func `a browser signature, once filled in, carries its signer: Safari the platform, the others a team`() {
        for entry in BrowserSigning.all {
            guard let signature = entry.signature else {
                continue
            }
            if entry.bucket == .safari {
                #expect(signature.signer == .platform)
            } else {
                #expect(signature.signer != .platform)
            }
        }
        #expect(BrowserTeam([]) == nil)
        #expect(BrowserTeam(Array("TEAM.1".utf8)) == nil)
        #expect(BrowserTeam(Array(repeating: UInt8(ascii: "A"), count: 33)) == nil)
        #expect(BrowserSignature(signingID: [], signer: .platform) == nil)
    }

    /// Each path as its source gives it (`WatchList.paths` names the source). The decoys alone have a fixed place:
    /// every other path follows the home folder, so that none names an account.
    @Test func `the watch list's paths are the ones their sources name, and every entry has one`() {
        let expected: KeyValuePairs<String, WatchTarget> = [
            "/Users/Shared/S6-decoys/": .decoys,
            "/.ssh/": .keys,
            "/.gnupg/": .keys,
            "/Library/Keychains/": .keys,
            "/.aws/": .cloudLogins,
            "/.config/gcloud/": .cloudLogins,
            "/.azure/": .cloudLogins,
            "/.kube/": .cloudLogins,
            "/Library/Safari/": .safariProfile,
            "/Library/Containers/com.apple.Safari/Data/Library/Safari/": .safariProfile,
            "/Library/Containers/com.apple.Safari/Data/Library/Cookies/": .safariProfile,
            "/Library/Application Support/Google/Chrome/": .chromeProfile,
            "/Library/Application Support/Firefox/Profiles/": .firefoxProfile,
        ]
        #expect(WatchList.paths.map(\.target) == expected.map(\.value))
        #expect(WatchList.paths.map(\.text) == expected.map { Array($0.key.utf8) })
        #expect(WatchList.paths.allSatisfy { $0.match == .folder })
        #expect(WatchList.paths.allSatisfy { ($0.base == .fixed) == ($0.target == .decoys) })
        #expect(Set(WatchList.paths.map(\.target)) == Set(WatchList.entries))
    }

    @Test func `the watch list's places are fixed`() {
        #expect(WatchList.entries == [.decoys, .keys, .cloudLogins, .safariProfile, .chromeProfile, .firefoxProfile])
        #expect(WatchList.place(of: .decoys) == 0)
        #expect(WatchList.place(of: .firefoxProfile) == 5)
        #expect(WatchList.place(of: .notOnList) == nil)
        #expect(Array(WatchTarget.ordered.prefix(WatchList.entries.count)) == WatchList.entries)
    }

    @Test func `every watch path starts with a slash, is plain, and ends with one exactly when it is a folder`() {
        for entry in WatchList.paths {
            #expect(entry.text.first == UInt8(ascii: "/"))
            #expect((entry.text.last == UInt8(ascii: "/")) == (entry.match == .folder))
            #expect(withObserved(entry.text) { WatchList.isPlain($0) })
            #expect(WatchList.entries.contains(entry.target))
        }
    }

    @Test func `the first process's number is the one the lab trees assume`() {
        #expect(FirstProcess.number == 1)
    }

    @Test func `the lab trees expect forty children, forty forks deep, one double fork and one helper`() {
        #expect(LabTree.ordered.map(\.expected) == [40, 40, 1, 1])
    }
}
