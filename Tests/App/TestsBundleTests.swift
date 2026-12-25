// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the bundle of these tests is made of (docs/engineering/views.md §5.5).
@MainActor
struct TestsBundleTests {
    /// The app's Info.plist names the address and the key for updates. No run of the tests has either, not even their
    /// names, though the bundle compiles the files that lie beside it.
    @Test func `the tests' bundle has an Info.plist of its own, with nothing of the app's`() throws {
        let info = try #require(Bundle(for: ItemInNoBar.self).infoDictionary)
        #expect(info["CFBundleIdentifier"] != nil)
        #expect(info.keys.filter { $0.hasPrefix("SU") || $0.hasPrefix("Sight") }.sorted() == [])
    }
}
