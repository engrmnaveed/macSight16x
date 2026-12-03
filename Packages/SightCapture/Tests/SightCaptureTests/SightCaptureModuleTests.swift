// SPDX-License-Identifier: Apache-2.0

import SightCapture
import Testing

struct SightCaptureModuleTests {
    @Test func `name matches the module`() {
        #expect(String(reflecting: SightCaptureModule.self) == "\(SightCaptureModule.name).SightCaptureModule")
    }
}
