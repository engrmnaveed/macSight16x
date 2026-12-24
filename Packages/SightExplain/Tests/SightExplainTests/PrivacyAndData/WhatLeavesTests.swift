// SPDX-License-Identifier: Apache-2.0

import SightExplain
import Testing

/// "What leaves this Mac" (M6-16): both requests the app makes, then "Nothing else."
struct WhatLeavesTests {
    static let download = "Sight downloads it when you choose to update. The server it comes from sees your internet "
        + "address too."

    @Test func `a copy that checks names the check and the update, then nothing else`() {
        let leaves = WhatLeaves(.automatic(title: "A check", sentence: "What it sends, to updates.example."))
        #expect(leaves.items.map(\.title) == ["A check", "An update you ask for"])
        #expect(leaves.items.map(\.text) == ["What it sends, to updates.example.", Self.download])
        #expect(leaves.ending == "Nothing else.")
        #expect(leaves.note == "Sight never sends what it records.")
    }

    @Test func `with the checks off both requests are still named, since the person can ask for one`() {
        let leaves = WhatLeaves(.off(title: "A check"))
        #expect(leaves.items.map(\.title) == ["A check", "An update you ask for"])
        #expect(leaves.items.map(\.text) == ["Off. Sight checks only when you ask.", Self.download])
        #expect(leaves.ending == "Nothing else.")
    }

    @Test func `a copy built from source sends nothing`() {
        let leaves = WhatLeaves(.builtFromSource)
        #expect(leaves.items.isEmpty)
        #expect(leaves.ending == "Nothing.")
        #expect(leaves.note == "This copy was built from source, so it doesn't check for updates.")
    }

    @Test func `demo mode sends nothing`() {
        let leaves = WhatLeaves(.demoMode)
        #expect(leaves.items.isEmpty)
        #expect(leaves.ending == "Nothing in demo mode.")
        #expect(leaves.note == nil)
    }
}
