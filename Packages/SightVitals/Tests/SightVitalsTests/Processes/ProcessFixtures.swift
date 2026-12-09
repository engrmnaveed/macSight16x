// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals

/// Made-up processes and passes. Every path is invented; none names an app on any real Mac.
enum ProcessFixtures {
    /// The start time most fixtures use, in microseconds since 1970.
    static let start: Int64 = 1_796_342_400_000_000

    static let time = Date(timeIntervalSince1970: 1_796_342_400)

    /// The first pass of a run: no previous one.
    static let first = SampleContext(time: time, sincePrevious: nil, isContinuous: false)

    /// A pass that follows the previous one by `seconds`, with nothing between.
    static func after(_ seconds: Double) -> SampleContext {
        SampleContext(
            time: time.addingTimeInterval(seconds),
            sincePrevious: .milliseconds(Int64(seconds * 1000)),
            isContinuous: true
        )
    }

    /// A pass that follows the previous one by `seconds`, with a hole between.
    static func afterHole(_ seconds: Double) -> SampleContext {
        SampleContext(
            time: time.addingTimeInterval(seconds),
            sincePrevious: .milliseconds(Int64(seconds * 1000)),
            isContinuous: false
        )
    }

    static func key(_ pid: Int32, start: Int64 = start) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: start)
    }

    /// One process's counters. CPU time is in seconds here for readability, and kept in nanoseconds.
    static func counters(
        _ pid: Int32,
        start: Int64 = start,
        path: String? = nil,
        cpuSeconds: Double = 0,
        footprint: UInt64 = 0,
        read: UInt64 = 0,
        written: UInt64 = 0,
        joules: Double = 0,
        startedAt: Double = -1000
    ) -> ProcessCounters {
        let observed = path.map(ObservedString.init)
        return ProcessCounters(
            key: key(pid, start: start),
            name: .known(ObservedString("process \(pid)")),
            path: observed.map { .known($0) } ?? .unknown(.notReported),
            app: observed.flatMap(AppBundle.containing(executable:)),
            cpuTime: UInt64(cpuSeconds * 1e9),
            footprint: footprint,
            diskRead: read,
            diskWritten: written,
            energy: UInt64(joules * 1e9),
            started: time(startedAt).absolute
        )
    }

    /// A pass of the person's own processes, begun `at` seconds into the test.
    static func pass(
        _ processes: [ProcessCounters],
        notReadable: Int = 0,
        exited: Int = 0,
        ticks: Observed<[CPUTicks]> = .unknown(.notReported),
        at seconds: Double = 0
    ) -> ProcessPass {
        ProcessPass(
            scope: .sameUser,
            processes: processes,
            notReadable: notReadable,
            exited: exited,
            coreTicks: ticks,
            time: time(seconds)
        )
    }

    /// A snapshot from two passes stamped as the context says: the previous one at 0 s and the current one when the
    /// context puts it.
    static func snapshot(previous: ProcessPass?, current: ProcessPass, context: SampleContext) -> ProcessSnapshot {
        let seconds = context.sincePrevious.map { $0 / .seconds(1) } ?? 0
        return ProcessSnapshotBuilder.snapshot(
            previous: previous.map { stamped($0, at: 0) },
            current: stamped(current, at: seconds),
            context: context
        )
    }

    /// The same pass, begun `seconds` into the test.
    static func stamped(_ pass: ProcessPass, at seconds: Double) -> ProcessPass {
        ProcessPass(
            scope: pass.scope,
            processes: pass.processes,
            notReadable: pass.notReadable,
            exited: pass.exited,
            coreTicks: pass.coreTicks,
            time: time(seconds)
        )
    }

    /// The time `seconds` into the test, on both of a pass's clocks. Mach absolute time is counted in nanoseconds
    /// here and starts an hour before the test, so a start time before the test is still a positive number.
    static func time(_ seconds: Double) -> ProcessPassTime {
        let nanoseconds = UInt64((3600 + seconds) * 1e9)
        return ProcessPassTime(absolute: nanoseconds, continuous: nanoseconds)
    }

    /// Every core's ticks, each core with the same busy and idle counts.
    static func ticks(cores: Int, busy: UInt32, idle: UInt32) -> Observed<[CPUTicks]> {
        .known(Array(repeating: CPUTicks(user: busy, system: 0, idle: idle, nice: 0), count: cores))
    }

    /// The paths of a made-up app with two helpers, and a tool outside any app.
    enum Paths {
        static let app = "/Applications/Example.app/Contents/MacOS/Example"
        static let helper =
            "/Applications/Example.app/Contents/Frameworks/Example Helper.app/Contents/MacOS/Example Helper"
        static let renderer =
            "/Applications/Example.app/Contents/Frameworks/Example Helper (Renderer).app/Contents/MacOS/Example Helper"
        static let other = "/Applications/Other.app/Contents/MacOS/Other"
        static let tool = "/usr/local/bin/example-tool"
    }
}
