// SPDX-License-Identifier: Apache-2.0

import SightDemo
import Testing

struct SightDemoModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightDemoModule.self) == "\(SightDemoModule.name).SightDemoModule")
    }
}
