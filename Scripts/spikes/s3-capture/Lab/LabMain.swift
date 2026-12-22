// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import S3Shared

/// Spike S3's lab tool: it makes known traffic on the test Mac, so that a capture can be checked against it.
///
/// Exit status: 0 when the run counts, 1 when it does not, 2 for a usage error or when started as root.
@main
enum LabMain {
    /// The longest any run takes, the slowest step included.
    static let watchdogSeconds: UInt32 = 170

    static func main() {
        guard !Privilege.isRoot, let invocation = LabArguments.parse(Array(CommandLine.arguments.dropFirst())) else {
            FileHandle.standardError.write(Data((LabArguments.usage + "\n").utf8))
            exit(2)
        }
        Watchdog.start(seconds: watchdogSeconds)
        switch invocation {
        case let .child(port):
            exit(ShortChild.run(port: port) ? 0 : 1)
        case let .run(command, truth):
            // Checked before any traffic is made: a file left from an earlier run would be taken for this one's.
            guard !TruthFile.exists(at: truth), let system = LiveSystem.current() else {
                FileHandle.standardError.write(Data("s3-lab: the truth file exists already, or cannot start\n".utf8))
                exit(1)
            }
            var run = LabRun(command, system: system)
            run.run()
            exit(finish(&run, truth: truth) ? 0 : 1)
        }
    }

    /// Writes the truth file, then prints the report. True when both worked.
    static func finish(_ run: inout LabRun, truth: String) -> Bool {
        do {
            try TruthFile.write(run.truth, to: truth)
        } catch {
            run.report.outcome = .truthNotWritten
        }
        guard let json = ReportJSON.encode(run.report) else {
            return false
        }
        FileHandle.standardOutput.write(json)
        return run.report.outcome == .completed
    }
}

/// A short child's whole life: one connection to the lab's server, a fixed pattern, the answer, and the end about 20
/// milliseconds after it began.
enum ShortChild {
    static func run(port: UInt16) -> Bool {
        let began = uptimeNanoseconds()
        let deadline = began + 2_000_000_000
        let connection = LabSocket.connect(to: .loopback(.ipv4, port: port), untilNs: deadline)
        guard connection >= 0 else {
            return false
        }
        defer { close(connection) }
        let pattern = [UInt8](repeating: Fixed.patternByte, count: LabPlan.childBytes)
        guard LabSocket.send(connection, pattern, untilNs: deadline),
              LabSocket.drain(connection, limit: LabPlan.pageLimit, untilNs: deadline) == LabPlan.childAnswer.count
        else {
            return false
        }
        let lived = uptimeNanoseconds() - began
        if lived < LabPlan.childLifeNs {
            usleep(UInt32((LabPlan.childLifeNs - lived) / 1000))
        }
        return true
    }
}
