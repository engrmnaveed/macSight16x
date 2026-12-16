// SPDX-License-Identifier: Apache-2.0

import Darwin

/// The lab tool's scenarios. Part 3c moves the one list to Lab/Scenario.swift and adds the rest.
enum LabScenario: String, CaseIterable {
    /// A mark, run from the test account's home folder, so that the client learns it from the lab tool's start.
    case home
}

/// Runs one scenario and prints one JSON line of numbers and fixed names: never a path, a name, an argument or a host.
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
        let start = wallMilliseconds()
        switch scenario {
        case .home:
            break
        }
        let end = wallMilliseconds()
        print("{\"scenario\":\"\(scenario.rawValue)\",\"startMs\":\(start),\"endMs\":\(end)}")
        return 0
    }

    /// The wall clock, in milliseconds since 1970.
    private static func wallMilliseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_REALTIME) / 1_000_000
    }
}
