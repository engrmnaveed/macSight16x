// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import Testing

struct SightActorsCoreModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightActorsCoreModule.self) == "\(SightActorsCoreModule.name).SightActorsCoreModule")
    }
}
