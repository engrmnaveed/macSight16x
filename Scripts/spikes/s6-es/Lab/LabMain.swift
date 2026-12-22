// SPDX-License-Identifier: Apache-2.0

import Darwin

/// Runs one scenario and prints one line of JSON (`LabReport`): numbers and fixed names, never a path, a name or an
/// argument.
///
/// Exit status: 0 when the scenario did all it set out to do, 1 when it did not (the line says how far it came, and the
/// last error number), 2 for a usage error, which runs nothing. A file in Documents that the system does not let the
/// lab tool open is a measurement, and ends with 0.
enum LabMain {
    static func run(_ arguments: [String]) -> Int32 {
        if arguments == ["--list"] {
            for scenario in LabScenario.allCases {
                print(scenario.rawValue)
            }
            return 0
        }
        guard arguments.count == 1, let scenario = LabScenario(rawValue: arguments[0]) else {
            fputs("usage: s6-lab --list | s6-lab <scenario>\n", stderr)
            return 2
        }
        // The system ends the lab tool if a scenario overruns; its children end by themselves.
        alarm(LabPlan.longestSeconds)
        let startMs = wallMilliseconds()
        let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let outcome = LabWork.run(scenario)
        let end = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let report = LabReport(
            scenario: scenario, startMs: startMs, endMs: wallMilliseconds(), elapsedNs: end - start, outcome: outcome
        )
        print(report.line)
        return outcome.complete ? 0 : 1
    }

    /// The wall clock, in milliseconds since 1970.
    private static func wallMilliseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_REALTIME) / 1_000_000
    }
}
