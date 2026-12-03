// SPDX-License-Identifier: Apache-2.0

import SightIPC
import Testing

struct SightIPCModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightIPCModule.self) == "\(SightIPCModule.name).SightIPCModule")
    }
}
