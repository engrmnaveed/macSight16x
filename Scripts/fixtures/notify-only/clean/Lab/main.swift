// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// Made up: what the lab tool may do. It reads its arguments, prints, ends with a status, and starts programs only
/// through Lab/Children.c.
enum Lab {
    static func run(_ arguments: [String]) -> Int32 {
        var status: Int32 = 0
        let error = s6_lab_run(S6LabProgramTrue, S6LabWayForkThenExec, &status)
        print(arguments.count, error, status)
        return error == 0 ? 0 : 1
    }
}

extension Lab {
    static let started = Date.now
}

exit(Lab.run(CommandLine.arguments))
