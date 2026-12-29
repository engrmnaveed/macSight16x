// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import TrafficLab

let status = await LabCommand.run(
    arguments: Array(CommandLine.arguments.dropFirst()),
    program: Bundle.main.executablePath ?? CommandLine.arguments[0],
    say: { FileHandle.standardOutput.write(Data(($0 + "\n").utf8)) }
)
exit(status)
