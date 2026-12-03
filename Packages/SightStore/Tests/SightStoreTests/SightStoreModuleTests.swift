// SPDX-License-Identifier: Apache-2.0

import SightStore
import Testing

struct SightStoreModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightStoreModule.self) == "\(SightStoreModule.name).SightStoreModule")
    }
}
