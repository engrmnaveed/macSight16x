// SPDX-License-Identifier: Apache-2.0

// What the spike writes down. A report is built from unsigned and signed 64-bit numbers, Booleans, fixed cases and
// records of those: no text, no bytes, no 32-bit number (a process number is one), so no path, name, identifier, token
// or process number can be put in one without changing a type the schema test reads. ReportSchemaTests walks a fully
// filled report and fails if a field of any other kind, or a field whose label ends like one of those, is added.

/// A record in a report: numbers, Booleans, fixed cases and other records only, never text.
protocol ReportRecord: Codable, Sendable, Equatable {}

/// A fixed enumeration in a report. Its case names are the only text a report holds.
protocol ReportEnum: Codable, Sendable, Equatable, CaseIterable, RawRepresentable where RawValue == String {
    /// Every case, in the order of `allCases`, made once: the handler finds a case's place in it without making an
    /// array each time, as `allCases` may. Each type sets it to `allCases`; a test holds every type to that.
    static var ordered: [Self] { get }
}

extension ReportEnum {
    /// The case's place in `ordered`, for the fixed arrays that keep one count per case.
    var position: Int {
        Self.ordered.firstIndex(of: self) ?? 0
    }
}

/// Every fixed enumeration a report holds, in one list. The client touches each one's `ordered` at start, before it
/// subscribes, so that no list is first made in a handler. ReportSchemaTests holds this list to its own.
enum ReportEnumerations {
    static let all: [any ReportEnum.Type] = [
        ClientRole.self, EventKind.self, PermissionKind.self, ServiceForm.self, SubjectBucket.self, IdentityType.self,
        PermissionChangeType.self, AuthorizationRight.self, AuthorizationReason.self, ProcessBucket.self,
        StartupItemType.self, OwnerBucket.self, FileAccess.self, WatchTarget.self, NewClientOutcome.self,
        SetupStep.self, LabTree.self, HomeFolderState.self, ReportWriteOutcome.self,
    ]
}

/// The version of the report format. A reader refuses a report of another version.
enum ReportFormat {
    static let version: UInt64 = 1
}

/// One moment, on two clocks. The client reads its clocks; this code is handed the readings.
struct ClockRecord: ReportRecord {
    /// Milliseconds since 1 January 1970 UTC.
    var wallMs: Int64 = 0
    /// Nanoseconds since the Mac started, counting time asleep.
    var continuousNs: UInt64 = 0
}

/// The macOS version a report was made on.
struct OSVersionRecord: ReportRecord {
    var major: UInt64 = 0
    var minor: UInt64 = 0
    var patch: UInt64 = 0
}

/// What the client itself has used so far.
struct ClientCostRecord: ReportRecord {
    var userCPUNs: UInt64 = 0
    var systemCPUNs: UInt64 = 0
    /// Memory held now, in bytes.
    var residentBytes: UInt64 = 0
    /// The most memory held at once, in bytes.
    var peakResidentBytes: UInt64 = 0
}

/// Everything the client reports, at one moment. Numbers and fixed cases only (`ReportRecord`).
struct S6Report: ReportRecord {
    var format = ReportFormat.version
    var osVersion = OSVersionRecord()
    /// The build's UTC date and time, `yyyymmddHHMMSS`, or zero for a build made without the spike's script.
    var buildStamp: UInt64 = 0
    var written = ClockRecord()
    var clientStarted = ClockRecord()
    /// One per client, in the order of `ClientRole.allCases`.
    var clients: [ClientRecord] = []
    /// One per event kind, in the order of `EventKind.allCases`.
    var kinds: [KindRecord] = []
    /// Messages by their version: the count at index `n` is of version `n`, and the last counts every version from
    /// there up.
    var messageVersions: [UInt64] = []
    var lineage = LineageRecord()
    var lab = LabRecord()
    var permissionChanges: [PermissionChangeRecord] = []
    var permissionChangeCapacity: UInt64 = 0
    /// Permission changes that came when the list was full, and so are counted here and kept nowhere.
    var permissionChangesNotKept: UInt64 = 0
    var startupItems: [StartupItemRecord] = []
    var startupItemCapacity: UInt64 = 0
    var startupItemsNotKept: UInt64 = 0
    /// File opens by watch-list entry, access and opener; only the cells that are not zero.
    var fileOpens: [FileOpenCell] = []
    /// One row per minute, oldest first.
    var minutes: [MinuteRecord] = []
    var minuteCapacity: UInt64 = 0
    /// Rows written over because the ring was full: the oldest minutes, gone from `minutes`.
    var minutesOverwritten: UInt64 = 0
    /// Times a minute earlier than the newest row was handed in. Counted in the newest row.
    var minuteClockBackwards: UInt64 = 0
    var cost = ClientCostRecord()
    /// The client's own running (`RunRecord`). `SpikeState.report` leaves it empty; the client fills it.
    var run = RunRecord()
}
