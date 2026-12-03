// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions
import Testing

struct SightActorsSessionsModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightActorsSessionsModule.self) ==
            "\(SightActorsSessionsModule.name).SightActorsSessionsModule")
    }
}
