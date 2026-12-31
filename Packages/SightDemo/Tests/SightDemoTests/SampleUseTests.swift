// SPDX-License-Identifier: Apache-2.0

@testable import SightDemo
import Testing

/// How the sample tables' rows are read: the order of a row's figures, and the mistakes that cannot pass unseen.
struct SampleUseTests {
    @Test func `a row's figures are the share, the memory, the bytes read and written, and the watts`() {
        let use = SampleUse(7, "tool", "/usr/bin/tool", [0.25, 4096, 100, 200, 1.5])
        #expect(use.pid == 7 && use.name == "tool" && use.path == "/usr/bin/tool")
        #expect(use.share == 0.25 && use.memory == 4096 && use.read == 100 && use.write == 200 && use.power == 1.5)
    }

    @Test(arguments: [[Double](), [1, 2, 3, 4], [1, 2, 3, 4, 5, 6]])
    func `a row with another number of figures has none that is a number, so a test refuses it`(figures: [Double]) {
        let use = SampleUse(7, "tool", "/usr/bin/tool", figures)
        let all = [use.share, use.memory, use.read, use.write, use.power]
        #expect(all.allSatisfy { $0.isNaN })
    }

    @Test func `a path relative to a bundle is put inside it, and a whole path is left alone`() {
        let relative = SampleUse(7, "tool", "Contents/MacOS/tool", [0, 0, 0, 0, 0]).inside("/Applications/Tool.app")
        #expect(relative.path == "/Applications/Tool.app/Contents/MacOS/tool")
        let whole = SampleUse(8, "tool", "/usr/bin/tool", [0, 0, 0, 0, 0]).inside("/Applications/Tool.app")
        #expect(whole.path == "/usr/bin/tool")
    }

    @Test func `another share changes nothing else`() {
        let use = SampleUse(7, "tool", "/usr/bin/tool", [0.25, 4096, 100, 200, 1.5])
        let moved = use.withShare(0.5)
        #expect(moved.share == 0.5)
        #expect(moved.pid == use.pid && moved.memory == use.memory && moved.read == use.read)
        #expect(moved.write == use.write && moved.power == use.power && moved.path == use.path)
    }

    @Test func `paths in a sample app include the bundle, and a tool keeps its whole path`() {
        let app = SampleApp(
            in: "/Applications/Tool.app",
            [SampleUse(7, "tool", "Contents/MacOS/tool", [0, 0, 0, 0, 0])]
        )
        #expect(app.processes.first?.path == "/Applications/Tool.app/Contents/MacOS/tool")
        let lone = SampleApp(lone: SampleUse(8, "tool", "/usr/bin/tool", [0, 0, 0, 0, 0]))
        #expect(lone.processes.map(\.path) == ["/usr/bin/tool"])
    }

    @Test func `parts add up to their total, and whole parts are whole`() {
        #expect(SampleUsage.parts(1, 4) == [0.25, 0.25, 0.25, 0.25])
        let whole = SampleUsage.wholeParts(10, 3)
        #expect(whole == [3, 3, 4])
        #expect(SampleUsage.wholeParts(2_254_857_830.4, 200).reduce(0, +) == 2_254_857_830)
        #expect(SampleUsage.wholeParts(2_254_857_830.4, 200).allSatisfy { $0 == $0.rounded() })
    }
}
