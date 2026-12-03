// SPDX-License-Identifier: Apache-2.0

import SightVitals
import Testing

struct SightVitalsModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightVitalsModule.self) == "\(SightVitalsModule.name).SightVitalsModule")
    }
}
