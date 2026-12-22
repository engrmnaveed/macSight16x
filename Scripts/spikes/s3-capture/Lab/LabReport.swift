// SPDX-License-Identifier: Apache-2.0

import S3Shared

/// What the lab prints on its standard output: what it made and how long that took. Numbers and fixed cases only; the
/// ports and process numbers go to the truth file, never here.
struct LabReport: ReportRecord {
    /// The version of this format. A reader refuses a report of another version.
    static let formatVersion: Int64 = 1

    var format = LabReport.formatVersion
    var command: LabCommandName
    var outcome = LabOutcome.completed
    var started = ClockReading.now()
    var ended = ClockReading()
    var system = OSVersionRecord.current()
    var usage = UsageRecord()
    var steps: [StepRecord] = []
    var networkQuality: NetworkQualityRecord?
}

enum LabCommandName: String, ReportEnum {
    case known, load
}

/// Whether the lab could do its work. A connection that failed is a result, counted in its step.
enum LabOutcome: String, ReportEnum {
    case completed
    /// The truth file could not be written, so the tally has nothing to check against: the run does not count.
    case truthNotWritten
}

/// What a step makes. The traffic groups of the truth file, and the name lookups, which a system service carries.
enum StepName: String, ReportEnum {
    case loopbackTCP, loopbackUDP, pageSocket, pageNetwork, lookups, shortChildren, otherNameChild, bulk
}

/// One step: how many connections, exchanges or lookups it planned, how many went through whole, the bytes that
/// arrived, and the time.
struct StepRecord: ReportRecord {
    var step: StepName
    var planned: UInt64 = 0
    var completed: UInt64 = 0
    var bytes: UInt64 = 0
    var elapsedNs: UInt64 = 0
}

/// How a program the lab started ended.
enum ChildEnding: String, ReportEnum {
    case succeeded, failed, timedOut, notStarted
}

/// One run of Apple's `networkQuality`: three of its numbers, in thousandths, or nil where it gave none.
struct NetworkQualityRecord: ReportRecord {
    var ending: ChildEnding
    var downlinkThousandths: Int64?
    var uplinkThousandths: Int64?
    var responsivenessThousandths: Int64?
    var elapsedNs: UInt64 = 0
}
