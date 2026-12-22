// SPDX-License-Identifier: Apache-2.0

/// What a scenario measured, by fixed name.
enum LabMeasure: String, CaseIterable, Sendable {
    /// How many children, opens or files the scenario set out to make, and how many it made as it should.
    case planned, done
    /// Opens of a decoy for reading and for writing that the system allowed.
    case reads, writes
    /// Whether the file in Documents could be opened, and whether it held the fixed text: 0 or 1.
    case opened, matched
    /// Whether the lab tool ran in the account's home folder: 0 or 1.
    case inHomeFolder
    /// Whether the process that started this one was gone, so that the first process had taken it over: 0 or 1.
    case detached
    /// The last error number the system gave, or 0.
    case error
}

/// What a scenario came to: its measures, and whether it did all it set out to do.
struct LabOutcome: Sendable, Equatable {
    var measures: [LabMeasure: Int64] = [:]
    var complete = true

    /// The outcome of a scenario that counts what it made against what it planned.
    static func counted(planned: Int, done: Int, error: Int32) -> LabOutcome {
        LabOutcome(
            measures: [.planned: Int64(planned), .done: Int64(done), .error: Int64(error)],
            complete: planned == done && error == 0
        )
    }
}

/// One run of a scenario, printed as one line of JSON that holds numbers and fixed names only: never a path, a name, an
/// argument or a file's text.
struct LabReport: Sendable, Equatable {
    let scenario: LabScenario
    /// The wall clock at the start and the end, in milliseconds since 1970, to find the run in the client's minutes.
    var startMs: UInt64
    var endMs: UInt64
    /// How long the run took, in nanoseconds, from a clock that is never set back.
    var elapsedNs: UInt64
    var outcome: LabOutcome

    var line: String {
        var fields = [
            "\"scenario\":\"\(scenario.rawValue)\"", "\"startMs\":\(startMs)", "\"endMs\":\(endMs)",
            "\"elapsedNs\":\(elapsedNs)",
        ]
        for measure in LabMeasure.allCases {
            if let value = outcome.measures[measure] {
                fields.append("\"\(measure.rawValue)\":\(value)")
            }
        }
        return "{" + fields.joined(separator: ",") + "}"
    }
}
