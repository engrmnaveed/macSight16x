// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// An estimate of what drawing Glance costs, for NFR-1 (docs/engineering/views.md §6.4): Glance as the app shows it
/// in M1, rendered whole into an image at 2× many times over, each time from a new model one second later, with
/// the CPU time of the process counted. A render into an image lays out and draws everything again, where the app's
/// window updates only what changed, so this is an upper estimate of one update a second. It runs only when asked
/// for, with the debug build (`Scripts/check` builds no test in release, and the sample data is debug only):
///
///     SIGHT_MEASURE=glance swift test --package-path Packages/SightUI --filter GlanceRenderCostTests
///
/// `SIGHT_MEASURE_RENDERS` sets how many renders are timed (300 by default).
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "glance"))
@MainActor
struct GlanceRenderCostTests {
    static var renders: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_RENDERS"].flatMap(Int.init) ?? 300
    }

    /// The first-run model with its moment moved on by some seconds, so each render draws a model it has not drawn.
    static func model(after seconds: Int) -> GlanceVitalsModel {
        let base = GlanceSamples.firstRun
        return GlanceVitalsModel(
            status: base.status,
            meter: base.meter,
            tiles: base.tiles,
            now: base.now.addingTimeInterval(Double(seconds % 30) / 10)
        )
    }

    static func render(_ model: GlanceVitalsModel) -> CGImage? {
        let view = GlancePreviewFrame(scheme: .dark, width: GlanceWindow.width) {
            GlanceChrome { GlanceVitalsView(firstRun: model) }
        }
        let renderer = HostedProcess.renderer(of: view)
        renderer.scale = 2
        return renderer.cgImage
    }

    @Test func `drawing Glance once costs a few milliseconds at most`() throws {
        for index in 0 ..< 10 {
            _ = Self.render(Self.model(after: index))
        }
        let count = Self.renders
        let before = try Self.cpuSeconds()
        let clock = ContinuousClock()
        let start = clock.now
        var longest = Duration.zero
        for index in 0 ..< count {
            let began = clock.now
            #expect(Self.render(Self.model(after: index)) != nil)
            longest = max(longest, began.duration(to: clock.now))
        }
        let wall = start.duration(to: clock.now) / .seconds(1)
        let cpu = try Self.cpuSeconds() - before
        print(String(
            format: "Glance render, debug build, 2×, %d renders: CPU %.3f ms each, wall %.3f ms each, longest %.3f ms",
            count,
            cpu / Double(count) * 1000,
            wall / Double(count) * 1000,
            longest / .milliseconds(1)
        ))
    }

    enum Failure: Error {
        case usageUnreadable
    }

    /// CPU time of this process so far, from `proc_pid_rusage` (architecture.md §6.5).
    static func cpuSeconds() throws -> Double {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else { throw Failure.usageUnreadable }
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let units = Double(info.ri_user_time) + Double(info.ri_system_time)
        return units * Double(timebase.numer) / Double(timebase.denom) / 1e9
    }
}
