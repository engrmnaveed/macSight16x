// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightVitals
import Testing

/// Glance's status lines and the menu bar item's spoken label, word for word from the copy guide (§4, §5) and the
/// A5 frame.
struct GlanceStatusTextTests {
    @Test func `the first-run sentence is the copy guide's`() {
        #expect(GlanceStatusText.sentence == "Vitals are live.")
    }

    @Test func `the second line says the Mac is offline only when connectivity reads not connected`() {
        #expect(GlanceStatusText.detail(connectivity: .notConnected) == "This Mac is offline.")
        #expect(GlanceStatusText.detail(connectivity: .connected) == nil)
        // A path that a connection may set up, as a VPN on demand, is not offline.
        #expect(GlanceStatusText.detail(connectivity: .needsConnection) == nil)
        // Not read yet, or no reading: nothing is claimed.
        #expect(GlanceStatusText.detail(connectivity: nil) == nil)
    }

    @Test func `every connectivity has its second line decided`() {
        let offline = NetworkConnectivity.allCases.filter { GlanceStatusText.detail(connectivity: $0) != nil }
        #expect(offline == [.notConnected])
    }

    /// The A5 frame's label, and the copy guide's for demo mode. Neither claims a value (a lead's ruling on M1-10).
    @Test func `the menu bar item is read as the product, vitals only, or demo mode`() {
        #expect(GlanceStatusText.statusItemLabel(isDemo: false) == "\(SightProduct.name), vitals only")
        #expect(GlanceStatusText.statusItemLabel(isDemo: true) == "\(SightProduct.name), demo mode")
    }
}
