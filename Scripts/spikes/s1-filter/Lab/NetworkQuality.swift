// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared

/// `nq --runs N` (question 13): runs macOS's own `networkQuality -c` N times, one after the other, and keeps only the
/// numbers of a fixed list of its keys. The tool reaches Apple's measurement servers, which it chooses itself; the lab
/// names no server. Its output is untrusted text: it is read up to a limit, parsed as JSON, and nothing of it leaves
/// the lab but those numbers and counts. Key names are compared with the lab's fixed list, never used as text.
enum NetworkQuality {
    /// The program and its arguments, fixed.
    static let executable = URL(fileURLWithPath: "/usr/bin/networkQuality")
    static let arguments = ["-c"]
    static let maximumRuns = 10
    static let defaultRuns = 5
    /// The most one run may take, and the most it may write.
    static let runTimeoutNs: UInt64 = 90 * Nanoseconds.second
    static let outputLimit = 65536
    /// The largest value kept, in either sign: anything beyond is not a measurement.
    static let valueLimit = 1e12

    /// Runs the tool, in a way the tests can stand in for.
    protocol Runner: Sendable {
        func run() -> BoundedProcess.Result
    }

    static func run(runs: Int, runner: some Runner) -> NetworkQualityRecord {
        let count = min(max(1, runs), maximumRuns)
        return NetworkQualityRecord(runs: (0 ..< count).map { _ in record(of: runner.run()) })
    }

    /// One run's record, from what the tool did and wrote.
    static func record(of result: BoundedProcess.Result) -> NetworkQualityRun {
        switch result.ending {
        case .notStarted:
            return NetworkQualityRun(outcome: .notStarted)
        case .timedOut:
            return NetworkQualityRun(outcome: .timedOut)
        case .outputTooLarge:
            return NetworkQualityRun(outcome: .outputTooLarge)
        case .signalled:
            return NetworkQualityRun(outcome: .exitedWithFailure)
        case let .exited(status):
            var run = parse(result.output)
            run.exitStatus = status
            if status != 0 {
                run.outcome = .exitedWithFailure
            }
            return run
        }
    }

    /// The numbers of the kept keys in one JSON object, and counts of everything else. Nothing else is read out.
    static func parse(_ output: [UInt8]) -> NetworkQualityRun {
        var run = NetworkQualityRun(outcome: .notJSON, outputBytes: output.count)
        guard output.count <= outputLimit,
              let object = try? JSONSerialization.jsonObject(with: Data(output)),
              let fields = object as? [String: Any]
        else {
            return run
        }
        run.outcome = .completed
        var kept = 0
        for key in NetworkQualityKey.allCases {
            var value = NetworkQualityValue(key: key)
            if let field = fields[key.rawValue] {
                kept += 1
                if let thousandths = thousandths(of: field) {
                    value.present = true
                    value.thousandths = thousandths
                } else {
                    run.rejectedValues += 1
                }
            }
            run.values.append(value)
        }
        run.otherKeys = fields.count - kept
        return run
    }

    /// A plain JSON number in range, in thousandths; nil for anything else (text, a Boolean, a list, an object).
    static func thousandths(of field: Any) -> Int64? {
        guard let number = field as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            return nil
        }
        let value = number.doubleValue
        guard value.isFinite, abs(value) <= valueLimit else {
            return nil
        }
        return Int64((value * 1000).rounded())
    }
}

/// The real tool, as `NetworkQuality` fixes it.
struct NetworkQualityRunner: NetworkQuality.Runner {
    func run() -> BoundedProcess.Result {
        BoundedProcess.run(
            executable: NetworkQuality.executable, arguments: NetworkQuality.arguments, environment: nil,
            outputLimit: NetworkQuality.outputLimit, timeoutNs: NetworkQuality.runTimeoutNs
        )
    }
}
