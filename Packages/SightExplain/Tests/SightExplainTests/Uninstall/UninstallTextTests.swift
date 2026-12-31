// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import Testing

/// The row in Settings, Advanced, that uninstalls Sight, and the closed list of what goes with it.
struct UninstallTextTests {
    @Test func `the row says what goes and what the person decides`() {
        #expect(UninstallText.heading == "Uninstall")
        #expect(UninstallText.rowTitle == "Remove \(SightProduct.name) from this Mac")
        #expect(UninstallText.rowCaption == "Removes the app and its settings, and stops it opening at login. You "
            + "choose whether what Sight recorded for this account is deleted too.")
        #expect(UninstallText.rowButton == "Uninstall \(SightProduct.name)…")
    }

    /// Every place is one of this app's own, named for its whole identifier: no other app's file is on the list.
    @Test(arguments: UninstallLeftover.allCases)
    func `every place is named for this app and stays inside the Library folder`(place: UninstallLeftover) throws {
        let parts = place.pathInLibrary.split(separator: "/", omittingEmptySubsequences: false)
        #expect(parts.count == 2)
        let name = try #require(parts.last)
        #expect(name == SightProduct.appBundleIdentifier || name.hasPrefix("\(SightProduct.appBundleIdentifier)."))
        #expect(!parts.contains { $0.isEmpty || $0 == "." || $0 == ".." })
    }

    @Test func `no two places are the same`() {
        #expect(Set(UninstallLeftover.allCases.map(\.pathInLibrary)).count == UninstallLeftover.allCases.count)
    }
}
