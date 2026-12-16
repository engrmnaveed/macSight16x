// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// An estimate of what drawing a dropdown in Glance costs, for NFR-1 (docs/engineering/views.md §6.4, §6.10). It runs
/// only when asked for:
///
///     SIGHT_MEASURE=dropdown swift test --package-path Packages/SightUI --filter DropdownRenderCostTests
///
/// and optimized, with the samples compiled in (they are debug only):
///
///     SIGHT_MEASURE=dropdown swift test -c release -Xswiftc -enable-testing -Xswiftc -DDEBUG \
///         --package-path Packages/SightUI --filter DropdownRenderCostTests
///
/// Two measures, each with the CPU time of the process counted:
///
/// - **Whole renders.** The CPU and memory dropdowns rendered whole into a new image at 2× many times over, each from a
///   model one second later: from the samples, whose lines hold a reading every five seconds, and with lines of a
///   reading every second, as the sampler's hour gives them in the app. Everything is laid out and drawn each time.
/// - **Updates.** The live models (`LiveDropdown`: every value moving each second, a pass every two seconds) given one
///   a second to one renderer, which keeps its views as a window does, so only the parts whose inputs changed are
///   built again; and, to set against it, the same model given again and again, which builds nothing and still draws
///   the whole image. Each update here draws the whole image, where a window draws only what changed: the update's
///   cost less the redrawing's is what building the changed parts costs. The builds of each part are counted.
///
/// `SIGHT_MEASURE_RENDERS` sets how many renders or updates of each are timed (300 by default).
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "dropdown"))
@MainActor
struct DropdownRenderCostTests {
    static var renders: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_RENDERS"].flatMap(Int.init) ?? 300
    }

    /// How the code under test was compiled: assertions are checked in a debug build only.
    static var build: String {
        var checked = false
        assert({
            checked = true
            return true
        }())
        return checked ? "debug build" : "optimized build"
    }

    /// A chart line with a reading every second, from the sample line's reading every five seconds.
    static func everySecond(_ metric: VitalMetric) -> VitalMetric {
        let points = metric.series.points
        guard let first = points.first else { return metric }
        let seconds = (points.last?.time.timeIntervalSince(first.time) ?? 0).rounded()
        let dense = (0 ... Int(seconds)).map { second in
            VitalPoint(
                time: first.time.addingTimeInterval(Double(second)),
                reading: points[min(second / 5, points.count - 1)].reading
            )
        }
        return VitalMetric(
            unit: metric.unit,
            availability: metric.availability,
            series: VitalSeries(readInterval: 1, points: dense)
        )
    }

    /// A7a with its moment moved on by some seconds, so each render draws a model it has not drawn.
    static func cpu(after seconds: Int, dense: Bool) -> CPUDropdown {
        let base = DropdownSamples.cpu
        let line = { (metric: VitalMetric) in dense ? everySecond(metric) : metric }
        return CPUDropdown(
            usage: base.usage,
            user: line(base.user),
            system: line(base.system),
            cores: base.cores,
            loadAverages: base.loadAverages,
            coreCount: base.coreCount,
            bootTime: base.bootTime,
            topUsers: base.topUsers,
            now: base.now.addingTimeInterval(Double(seconds % 30) / 10)
        )
    }

    /// A7b with its moment moved on by some seconds.
    static func memory(after seconds: Int, dense: Bool) -> MemoryDropdown {
        let base = DropdownSamples.memory
        let line = { (metric: VitalMetric) in dense ? everySecond(metric) : metric }
        return MemoryDropdown(
            usedShare: base.usedShare,
            used: base.used,
            app: line(base.app),
            wired: line(base.wired),
            compressed: line(base.compressed),
            swapUsed: base.swapUsed,
            swapTotal: base.swapTotal,
            pressure: base.pressure,
            installed: base.installed,
            topUsers: base.topUsers,
            now: base.now.addingTimeInterval(Double(seconds % 30) / 10)
        )
    }

    static func frame(_ dropdown: MetricDropdown, builds: DropdownBuilds? = nil) -> some View {
        DropdownPreviewFrame(scheme: .dark) {
            MetricDropdownView(dropdown, onBack: {})
        }
        .environment(\.dropdownBuilds, builds)
    }

    static func render(_ dropdown: MetricDropdown) -> CGImage? {
        let renderer = ImageRenderer(content: frame(dropdown))
        renderer.scale = 2
        return renderer.cgImage
    }

    /// What some work cost each time, in milliseconds.
    struct Timing {
        /// CPU time of the process.
        let cpu: Double
        /// Time on the clock.
        let wall: Double
        /// The longest single run, on the clock.
        let longest: Double
    }

    /// CPU and wall time of some work, and its longest single run.
    static func timed(_ count: Int, _ work: (Int) -> Void) throws -> Timing {
        let before = try GlanceRenderCostTests.cpuSeconds()
        let clock = ContinuousClock()
        let start = clock.now
        var longest = Duration.zero
        for index in 0 ..< count {
            let began = clock.now
            work(index)
            longest = max(longest, began.duration(to: clock.now))
        }
        let wall = start.duration(to: clock.now) / .seconds(1)
        let cpu = try GlanceRenderCostTests.cpuSeconds() - before
        return Timing(
            cpu: cpu / Double(count) * 1000,
            wall: wall / Double(count) * 1000,
            longest: longest / .milliseconds(1)
        )
    }

    @Test(arguments: [false, true])
    func `drawing a dropdown whole, measured`(dense: Bool) throws {
        let kinds: [(String, (Int) -> MetricDropdown)] = [
            ("CPU", { .cpu(Self.cpu(after: $0, dense: dense)) }),
            ("memory", { .memory(Self.memory(after: $0, dense: dense)) }),
        ]
        for (name, model) in kinds {
            // The models are made before the clock starts: only drawing is timed.
            let models = (0 ..< Self.renders).map(model)
            for index in 0 ..< 10 {
                _ = Self.render(model(index))
            }
            let time = try Self.timed(models.count) { #expect(Self.render(models[$0]) != nil) }
            print(String(
                format: "%@ dropdown drawn whole, %@, 2×, lines read every %@, %d renders: CPU %.3f ms each,"
                    + " wall %.3f ms each, longest %.3f ms",
                name, Self.build, dense ? "second" : "five seconds", models.count, time.cpu, time.wall, time.longest
            ))
        }
    }

    /// How a dropdown is laid out while it updates: as the references draw it, every part at once with every row
    /// closed; or as Glance shows it, at most 640 pt tall, with the top users' first row open, so the CPU dropdown's
    /// middle (697 pt whole) overflows and the scaffold puts it in `ViewThatFits` beside a scroll view.
    enum Arrangement: String, CaseIterable {
        case noLimitRowsClosed = "no height limit, every row closed"
        case glanceRowOpen = "Glance's 640 pt, a top user's row open"
    }

    /// The live models of a dropdown, as views in an arrangement.
    static func live(_ name: String, _ arrangement: Arrangement) -> (Int) -> AnyView {
        let open = arrangement == .glanceRowOpen
        return { second in
            if name == "CPU" {
                AnyView(CPUDropdownView(
                    LiveDropdown.cpu(at: second),
                    open: open ? DropdownSamples.cpuOpen : [],
                    onBack: {}
                ))
            } else {
                AnyView(MemoryDropdownView(
                    LiveDropdown.memory(at: second),
                    open: open ? DropdownSamples.memoryOpen : [],
                    onBack: {}
                ))
            }
        }
    }

    /// A view in an arrangement, counting its parts' builds.
    static func framed(_ view: AnyView, _ arrangement: Arrangement, builds: DropdownBuilds) -> AnyView {
        switch arrangement {
        case .noLimitRowsClosed:
            AnyView(DropdownPreviewFrame(scheme: .dark) { view }.environment(\.dropdownBuilds, builds))
        case .glanceRowOpen:
            AnyView(GlancePreviewFrame(scheme: .dark) { view }
                .environment(\.dropdownHeightLimit, DropdownLayout.maximumHeight)
                .environment(\.dropdownBuilds, builds))
        }
    }

    /// The live models given one a second to one renderer, in each arrangement: the cost of an update, and the parts
    /// built. In Glance's arrangement the CPU dropdown's middle overflows, and `ViewThatFits` builds each changed
    /// part of it twice; the renderer does not draw a scroll view's content, so its drawing is not in the figure.
    @Test(arguments: Arrangement.allCases)
    func `a dropdown updated once a second, measured`(arrangement: Arrangement) throws {
        for name in ["CPU", "memory"] {
            // Ten seconds to settle, then the timed ones; the models are made before the clock starts.
            let views = (0 ..< Self.renders + 10).map(Self.live(name, arrangement))
            let builds = DropdownBuilds()
            let renderer = ImageRenderer(content: Self.framed(views[0], arrangement, builds: builds))
            renderer.scale = 2
            for index in 0 ..< 10 {
                renderer.content = Self.framed(views[index], arrangement, builds: builds)
                _ = renderer.cgImage
            }
            let before = builds.counts
            let updates = try Self.timed(Self.renders) { index in
                renderer.content = Self.framed(views[index + 10], arrangement, builds: builds)
                #expect(renderer.cgImage != nil)
            }
            let built = DropdownBuilds.Part.allCases.compactMap { part -> String? in
                let count = builds[part] - before[part, default: 0]
                return count == 0 ? nil : String(
                    format: "%@ %.2f",
                    part.rawValue,
                    Double(count) / Double(Self.renders)
                )
            }
            print(String(
                format: "%@ dropdown updated with live models, %@, %@, 2×, %d updates: CPU %.3f ms each, wall %.3f"
                    + " ms each, longest %.3f ms",
                name, arrangement.rawValue, Self.build, Self.renders, updates.cpu, updates.wall, updates.longest
            ))
            print("\(name) dropdown, \(arrangement.rawValue), parts built per second: " + built.joined(separator: ", "))
        }
    }

    /// The samples' dropdowns with lines read every second, given to one renderer a tenth of a second apart, cycling
    /// through two seconds, while the samples' single readings, a second old, still stand: no reading changes, only
    /// "now". Every part was built again for each before this piece; now none is. It costs more than an update with
    /// live models, for a reason not found (views.md §6.10), so it is not taken as the cost of drawing alone.
    @Test func `a dropdown given a new moment and nothing else, measured`() throws {
        let kinds: [(String, (Int) -> MetricDropdown)] = [
            ("CPU", { .cpu(Self.cpu(after: $0, dense: true)) }),
            ("memory", { .memory(Self.memory(after: $0, dense: true)) }),
        ]
        for (name, model) in kinds {
            let models = (0 ..< 20).map(model)
            let renderer = ImageRenderer(content: Self.frame(models[0]))
            renderer.scale = 2
            for index in 1 ..< 10 {
                renderer.content = Self.frame(models[index])
                _ = renderer.cgImage
            }
            let time = try Self.timed(Self.renders) { index in
                renderer.content = Self.frame(models[(index + 10) % models.count])
                #expect(renderer.cgImage != nil)
            }
            print(String(
                format: "%@ dropdown given a new moment only, %@, 2×, lines read every second, %d updates: CPU %.3f"
                    + " ms each, wall %.3f ms each, longest %.3f ms",
                name, Self.build, Self.renders, time.cpu, time.wall, time.longest
            ))
        }
    }
}
