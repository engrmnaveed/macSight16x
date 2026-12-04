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
        joules: Double = 0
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
            energy: UInt64(joules * 1e9)
        )
    }

    /// A pass of the person's own processes.
    static func pass(
        _ processes: [ProcessCounters],
        notReadable: Int = 0,
        exited: Int = 0,
        ticks: Observed<[CPUTicks]> = .unknown(.notReported)
    ) -> ProcessPass {
        ProcessPass(scope: .sameUser, processes: processes, notReadable: notReadable, exited: exited, coreTicks: ticks)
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
