// SPDX-License-Identifier: Apache-2.0

import SightUI
import Testing

struct SightUIModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightUIModule.self) == "\(SightUIModule.name).SightUIModule")
    }
}
