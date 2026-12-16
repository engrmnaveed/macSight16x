// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared

// What the lab writes on standard output: one `LabReport`, as JSON. Like the filter's and the host's reports it holds
// numbers, Booleans and fixed cases only (`ReportRecord`), so no host name, address, path, service name or text from
// another program can leave the lab. LabReportTests walks a fully filled report and fails on a field of any other kind.

/// The lab's report: what ran, when, and what it measured.
struct LabReport: ReportRecord {
    /// The version of the lab's report format. A reader refuses a report of another version.
    static let formatVersion = 1

    var format = LabReport.formatVersion
    var command: LabCommandName
    var outcome: LabOutcome
    var started: ClockReading
    var ended: ClockReading
    var system: OSVersionRecord
    var names: NamesRecord?
    var loopback: LoopbackRecord?
    var burst: BurstRecord?
    var roundTrips: RoundTripRecord?
    var spawn: SpawnRecord?
    var networkQuality: NetworkQualityRecord?
    var xpcProbe: XPCProbeRecord?
}

/// The subcommand a report is from.
enum LabCommandName: String, ReportEnum {
    case names, loopback, burst, roundTrips, spawn, networkQuality, xpcProbe
}

/// Whether a subcommand ran to its end. A connection that failed or timed out is a measurement, not a failure: the run
/// still completed. `setupFailed` means it could not start (the lab's port taken, its own path unknown, no bundle).
enum LabOutcome: String, ReportEnum {
    case completed, setupFailed
}

/// How an attempt to connect ended.
enum ConnectOutcome: String, ReportEnum {
    case ready, failed, timedOut, notResolved
}

// MARK: names

/// One of the three cases of question 9, each to its own fixed name (`LabFixed`).
struct NameCaseRecord: ReportRecord {
    var name: LabName
    var outcome: ConnectOutcome
    var elapsedNs: UInt64 = 0
    /// The socket case only: how many addresses the system resolver gave, counted up to `NamesRun.addressLimit`.
    var addresses = 0
    /// The error's number when there was one (POSIX, `getaddrinfo`'s, or the DNS service's), else 0.
    var errorCode: Int32 = 0
}

struct NamesRecord: ReportRecord {
    var timeoutMs: Int
    var cases: [NameCaseRecord]
}

// MARK: loopback

/// How a transfer ended.
enum TransferOutcome: String, ReportEnum {
    /// Every planned byte (or datagram) went both ways.
    case completed
    /// It ended at its deadline, or the other end closed, before every planned byte went.
    case short
    case setupFailed
}

/// One transfer on the loopback interface, to the lab's port. Out is from the lab's client to its server, in is back.
struct TransferRecord: ReportRecord {
    var family: Family
    var transport: Transport
    var outcome: TransferOutcome
    var outPlannedBytes: UInt64 = 0
    var outSentBytes: UInt64 = 0
    /// What the lab's own server read.
    var outReceivedBytes: UInt64 = 0
    var inPlannedBytes: UInt64 = 0
    var inSentBytes: UInt64 = 0
    var inReceivedBytes: UInt64 = 0
    /// UDP only: datagrams sent, and those that came back (each is echoed once).
    var datagramsPlanned = 0
    var datagramsEchoed = 0
    var elapsedNs: UInt64 = 0
    /// Both directions' bytes over the whole time, in bytes a second.
    var bytesPerSecond: UInt64 = 0
}

struct LoopbackRecord: ReportRecord {
    var port: Int
    var transfers: [TransferRecord]
}

// MARK: burst

/// Where a burst connects: the lab's own server on the loopback interface, or `LabFixed.systemResolverName`.
enum BurstTarget: String, ReportEnum {
    case loopback, remote
}

/// The connections a burst started in one second of its plan, by how they ended.
struct BurstSecond: ReportRecord {
    var second = 0
    var started = 0
    var succeeded = 0
    var failed = 0
    var timedOut = 0
    var largestNs: UInt64 = 0
}

struct BurstRecord: ReportRecord {
    var target: BurstTarget
    var ratePerSecond: Int
    var seconds: Int
    var timeoutMs: Int
    var planned = 0
    var started = 0
    var succeeded = 0
    var failed = 0
    var timedOut = 0
    /// Not started, because `Burst.inFlightLimit` connections were still open.
    var notStarted = 0
    /// Still open at the burst's last bound, which only a connection that ignored its own timeout can be.
    var unfinished = 0
    /// Loopback only: connections the lab's server took.
    var accepted = 0
    var latency = HistogramRecord()
    var bySecond: [BurstSecond] = []
}

// MARK: rr

/// Round trips of one request size and one reply size, on one connection.
struct RoundTripSeries: ReportRecord {
    var requestBytes = 0
    var replyBytes = 0
    var planned = 0
    var completed = 0
    /// Round trips that had no full reply by their deadline. The first ends the series, on a connection whose state is
    /// no longer known; the rest are `notRun`.
    var timedOut = 0
    var notRun = 0
    var latency = HistogramRecord()
}

struct RoundTripRecord: ReportRecord {
    var timeoutMs: Int
    var series: [RoundTripSeries]
}

// MARK: spawn

/// How one child of `spawn` ended.
enum ChildOutcome: String, ReportEnum {
    case exitedCleanly, exitedWithFailure, timedOut, notStarted
}

struct SpawnRecord: ReportRecord {
    var planned = 0
    var exitedCleanly = 0
    var exitedWithFailure = 0
    var timedOut = 0
    var notStarted = 0
    /// Connections the lab's server took from the children.
    var accepted = 0
    /// From the start of each child to its end, as the parent saw them.
    var childNs = HistogramRecord()
}

// MARK: nq

/// The keys of `networkQuality -c` the lab keeps, each a number (**Verify** on the test Mac). The output's other keys
/// are counted, never kept: some hold text (a server's name, an interface's name, dates).
enum NetworkQualityKey: String, ReportEnum {
    case downlinkThroughput = "dl_throughput"
    case uplinkThroughput = "ul_throughput"
    case responsiveness
    case downlinkResponsiveness = "dl_responsiveness"
    case uplinkResponsiveness = "ul_responsiveness"
    case baseRTT = "base_rtt"
    case downlinkFlows = "dl_flows"
    case uplinkFlows = "ul_flows"
}

/// One kept key's value, in thousandths of the unit the tool gives it in.
struct NetworkQualityValue: ReportRecord {
    var key: NetworkQualityKey
    var present = false
    var thousandths: Int64 = 0
}

/// How one run of `networkQuality -c` ended.
enum NetworkQualityOutcome: String, ReportEnum {
    case completed
    case exitedWithFailure
    case timedOut
    /// It wrote more than `NetworkQuality.outputLimit` bytes: it was ended, and nothing it wrote was read.
    case outputTooLarge
    /// Its output was not one JSON object.
    case notJSON
    case notStarted
}

struct NetworkQualityRun: ReportRecord {
    var outcome: NetworkQualityOutcome
    var exitStatus: Int32 = 0
    var outputBytes = 0
    /// One value for every key the lab keeps, present or not.
    var values: [NetworkQualityValue] = []
    /// Keys of the output the lab does not keep: counted only.
    var otherKeys = 0
    /// Kept keys whose value was not a plain number in range.
    var rejectedValues = 0
}

struct NetworkQualityRecord: ReportRecord {
    var runs: [NetworkQualityRun]
}

// MARK: xpc-probe

/// What the filter's listener did with an unsigned client (question 20).
enum XPCProbeOutcome: String, ReportEnum {
    /// The connection ended before any reply: the listener refused the peer, or there is no such service.
    case refused
    /// A reply came: the listener let an unsigned client through.
    case accepted
    /// Neither, within `XPCProbe.timeoutNs`.
    case noAnswer
    /// The app given holds no system extension, or more than one.
    case extensionNotFound
    /// The extension's Info.plist names no Mach service of an acceptable shape.
    case serviceNameNotFound
}

struct XPCProbeRecord: ReportRecord {
    var outcome: XPCProbeOutcome
    var elapsedNs: UInt64 = 0
}
