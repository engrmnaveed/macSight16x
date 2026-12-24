// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import Testing

/// The first run's screens and their order (M1-16, M6-15).
struct FirstRunScreenTests {
    @Test func `there are four, and the new one stands where the frames ask for a permission`() {
        #expect(FirstRunScreen.allCases == [.welcome, .vitals, .connections, .menuBar])
        #expect(FirstRunScreen.allCases.map(\.number) == [1, 2, 3, 4])
    }

    @Test func `each leads to the one after it, and back`() {
        #expect(FirstRunScreen.allCases.map(\.next) == [.vitals, .connections, .menuBar, nil])
        #expect(FirstRunScreen.allCases.map(\.previous) == [nil, .welcome, .vitals, .connections])
    }
}
