// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What the CPU detail takes and the rules it keeps at its boundary: a list from outside is cut, a decoded detail keeps
/// the initializer's rules, and the window is the range ending now (B17). Nothing here draws.
struct CPUDetailInputTests {
    private let formatter = FixedRendering.formatter
    private let now = CPUDetailSamples.now

    private func model(_ detail: CPUDetail = CPUDetailSamples.detail()) -> CPUDetailModel {
        CPUDetailModel(detail, formatter: formatter)
    }

    @Test func `cores past the most and load averages past three are left out`() {
        let calm = CPUDetailSamples.detail()
        let detail = CPUDetail(
            now: now,
            range: .lastHour,
            usage: calm.usage,
            user: calm.user,
            system: calm.system,
            cores: (0 ..< 1000).map { _ in CPUDetailSamples.core(0.5) },
            loadAverages: (0 ..< 10).map { _ in SystemSamples.recent(.load, 1) },
            coreCount: .known(1000),
            bootTime: calm.bootTime,
            topUsers: nil
        )
        #expect(detail.cores.count == CPUDetail.maximumCores)
        #expect(detail.loadAverages.count == 3)
    }

    /// A detail decodes to what it was, and a decoded one keeps the rules of the initializer.
    @Test func `a detail survives a round trip and keeps its rules when decoded`() throws {
        let calm = CPUDetailSamples.veryMuch
        let data = try JSONEncoder().encode(calm)
        #expect(try JSONDecoder().decode(CPUDetail.self, from: data) == calm)

        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var stuffed = object
        let core = try #require((object["cores"] as? [Any])?.first)
        stuffed["cores"] = Array(repeating: core, count: 500)
        let decoded = try JSONDecoder().decode(
            CPUDetail.self,
            from: JSONSerialization.data(withJSONObject: stuffed)
        )
        #expect(decoded.cores.count == CPUDetail.maximumCores)
    }

    @Test func `the window is the range ending now`() {
        let detail = CPUDetailSamples.detail(.last24Hours)
        #expect(detail.window == DateInterval(start: now.addingTimeInterval(-86400), end: now))
        #expect(model(detail).window == detail.window)
    }
}
