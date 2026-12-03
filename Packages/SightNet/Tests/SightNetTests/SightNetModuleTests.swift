// SPDX-License-Identifier: Apache-2.0

import SightNet
import Testing

struct SightNetModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightNetModule.self) == "\(SightNetModule.name).SightNetModule")
    }
}
