// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import Testing

/// What the GPU panel draws and says, worked out without drawing (B16; docs/decisions.md #42).
struct SystemGPUPanelTests {
    private typealias Samples = SystemSamples

    @Test func `the GPU panel is its use and its line, with no list`() throws {
        let overview = Samples.overview()
        let model = try #require(SystemPanelModel.make(.gpu, in: overview, formatter: FixedRendering.formatter))
        #expect(model.label == "GPU")
        #expect(model.value?.shown == .text("12%"))
        #expect(model.detail == nil)
        #expect(model.headerSpoken == SpokenElement(label: "GPU", value: "12%"))
        #expect(model.scale == .fraction)
        #expect(model.users == nil)
        #expect(model.readings == nil)
        #expect(!model.opensDetail)
    }

    @Test func `a GPU that cannot be read has no panel, whatever the cause`() {
        for reason in [nil, .notOnThisMac, .needsMoreAccess, .notSupportedBySystem] as [VitalUnavailableReason?] {
            let gpu = SystemGPUPanel(usage: SystemMetricLine(Samples.unavailable(.fraction, reason)))
            #expect(!Samples.overview(sensors: nil, gpu: gpu).panels.contains(.gpu))
        }
        let waiting = SystemGPUPanel(usage: .notAnswered(.fraction))
        #expect(Samples.overview(sensors: nil, gpu: waiting).panels.contains(.gpu))
    }
}
