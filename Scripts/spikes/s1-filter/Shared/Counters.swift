// SPDX-License-Identifier: Apache-2.0

// The counts the filter keeps. Every one is a fixed field: adding to a count allocates nothing, and nothing here grows.
// Counts wrap rather than trap, so an overflowing count can never stop the filter.

/// Flows by the class of their remote address.
struct AddressClassCounts: ReportRecord {
    var loopback: UInt64 = 0
    var privateNetwork: UInt64 = 0
    var linkLocal: UInt64 = 0
    var multicastOrBroadcast: UInt64 = 0
    var unspecified: UInt64 = 0
    var publicNetwork: UInt64 = 0
    var nameOnly: UInt64 = 0
    var noEndpoint: UInt64 = 0
    var otherEndpoint: UInt64 = 0

    mutating func add(_ kind: AddressClass) {
        switch kind {
        case .loopback: loopback &+= 1
        case .privateNetwork: privateNetwork &+= 1
        case .linkLocal: linkLocal &+= 1
        case .multicastOrBroadcast: multicastOrBroadcast &+= 1
        case .unspecified: unspecified &+= 1
        case .publicNetwork: publicNetwork &+= 1
        case .nameOnly: nameOnly &+= 1
        case .noEndpoint: noEndpoint &+= 1
        case .otherEndpoint: otherEndpoint &+= 1
        }
    }
}

/// A number per class of remote port: flows, or bytes.
struct PortClassCounts: ReportRecord {
    var none: UInt64 = 0
    var dns: UInt64 = 0
    var http: UInt64 = 0
    var https: UInt64 = 0
    var dnsOverTLS: UInt64 = 0
    var lab: UInt64 = 0
    var other: UInt64 = 0

    mutating func add(_ kind: PortClass, _ amount: UInt64 = 1) {
        switch kind {
        case .none: none &+= amount
        case .dns: dns &+= amount
        case .http: http &+= amount
        case .https: https &+= amount
        case .dnsOverTLS: dnsOverTLS &+= amount
        case .lab: lab &+= amount
        case .other: other &+= amount
        }
    }
}

/// Flows by what their remote host name was.
struct HostnameCounts: ReportRecord {
    var absent: UInt64 = 0
    var empty: UInt64 = 0
    var ipLiteral: UInt64 = 0
    var name: UInt64 = 0
    var lengthUpTo15: UInt64 = 0
    var lengthUpTo31: UInt64 = 0
    var lengthUpTo63: UInt64 = 0
    var lengthUpTo127: UInt64 = 0
    var lengthUpTo253: UInt64 = 0
    var lengthOver253: UInt64 = 0
    var labSystemResolverName: UInt64 = 0
    var labSocketName: UInt64 = 0
    var labOwnResolverName: UInt64 = 0

    mutating func add(_ facts: HostnameFacts) {
        switch facts.shape {
        case .absent: absent &+= 1
        case .empty: empty &+= 1
        case .ipLiteral: ipLiteral &+= 1
        case .name: name &+= 1
        }
        addLength(facts.length)
        switch facts.lab {
        case .none: break
        case .systemResolverName: labSystemResolverName &+= 1
        case .socketName: labSocketName &+= 1
        case .ownResolverName: labOwnResolverName &+= 1
        }
    }

    private mutating func addLength(_ length: NameLength) {
        switch length {
        case .zero: break
        case .upTo15: lengthUpTo15 &+= 1
        case .upTo31: lengthUpTo31 &+= 1
        case .upTo63: lengthUpTo63 &+= 1
        case .upTo127: lengthUpTo127 &+= 1
        case .upTo253: lengthUpTo253 &+= 1
        case .over253: lengthOver253 &+= 1
        }
    }
}

/// Every new flow, counted by what it was (questions 5 to 11 of the runbook).
struct FlowCounters: ReportRecord {
    var flows: UInt64 = 0
    var socketFlows: UInt64 = 0
    var otherFlows: UInt64 = 0
    var outbound: UInt64 = 0
    var inbound: UInt64 = 0
    var directionOther: UInt64 = 0
    var ipv4: UInt64 = 0
    var ipv6: UInt64 = 0
    var familyOther: UInt64 = 0
    var tcp: UInt64 = 0
    var udp: UInt64 = 0
    var transportOther: UInt64 = 0
    var appToken: UInt64 = 0
    var appTokenAbsent: UInt64 = 0
    var appTokenMalformed: UInt64 = 0
    var processToken: UInt64 = 0
    var processTokenAbsent: UInt64 = 0
    var processTokenMalformed: UInt64 = 0
    /// Both tokens present and naming different processes: a system process made the flow for the app.
    var pidsDiffer: UInt64 = 0
    /// Both tokens name the same pid with a different pid version.
    var samePidOtherVersion: UInt64 = 0
    var startRead: UInt64 = 0
    /// `proc_pidinfo` said the process was gone (`ESRCH`).
    var startGone: UInt64 = 0
    /// `proc_pidinfo` was refused (`EPERM`), as a sandbox may refuse it.
    var startDenied: UInt64 = 0
    var startOtherError: UInt64 = 0
    /// The last `errno` of the other errors, so the report can name it.
    var startOtherLastErrno: Int64 = 0
    var addresses = AddressClassCounts()
    var ports = PortClassCounts()
    var names = HostnameCounts()
    /// Flows that found the identifier's batch full, and so are in these totals but in no bucket.
    var batchFull: UInt64 = 0
}

/// The filter's reports from the system, counted (questions 12 and 13).
struct ReportCounters: ReportRecord {
    var newFlow: UInt64 = 0
    var dataDecision: UInt64 = 0
    var flowClosed: UInt64 = 0
    var statistics: UInt64 = 0
    var otherEvent: UInt64 = 0
    var withoutFlow: UInt64 = 0
    var actionAllow: UInt64 = 0
    var actionFilterData: UInt64 = 0
    /// Reports of any other action. The filter never gives one, so this stays zero unless the system acted alone.
    var actionOther: UInt64 = 0
    /// A close of a flow the table held.
    var closedMatched: UInt64 = 0
    /// A close of a flow the table did not hold: it started before the filter, or found the table full.
    var closedUnmatched: UInt64 = 0
    var closedWithBytes: UInt64 = 0
    var closedWithoutBytes: UInt64 = 0
    var bytesIn: UInt64 = 0
    var bytesOut: UInt64 = 0
    /// Bytes of closed flows the table held, by the remote port's class.
    var bytesInByPort = PortClassCounts()
    var bytesOutByPort = PortClassCounts()
}

/// The flows of one bucket (questions 5, 8 and 10).
struct BucketCounters: ReportRecord {
    var bucket: PathBucket
    var flows: UInt64 = 0
    var outbound: UInt64 = 0
    var inbound: UInt64 = 0
    var appToken: UInt64 = 0
    var processToken: UInt64 = 0
    var pidsDiffer: UInt64 = 0
    /// The start of the process was read in the hot path.
    var startRead: UInt64 = 0
    var outboundTCP: UInt64 = 0
    var outboundUDP: UInt64 = 0
    var outboundTCPWithName: UInt64 = 0
    var outboundUDPWithName: UInt64 = 0
    var outboundWithIPLiteral: UInt64 = 0
    var loopback: UInt64 = 0
    var ports = PortClassCounts()
    /// When the flow's process was not the app, the bucket of that process: one count per bucket, in the order of
    /// `PathBucket.allCases`.
    var viaProcessBucket: [UInt64] = Array(repeating: 0, count: PathBucket.allCases.count)
    /// Flows whose bucket the flow-time identifier gave, from its cache or a read in `handleNewFlow`. The others were
    /// put here by the background pass. A process that changed hands during the read is `notIdentified` at flow time.
    var bucketAtFlowTime: UInt64 = 0
    /// Distinct processes (pid and pid version) among this bucket's flows since the last reset, as far as the
    /// identifier's set of them has room (`IdentifierStats.distinctNotCounted`).
    var distinctProcesses: UInt64 = 0
    /// The bucket of the parent of the flow's process, read by the background pass: one count per bucket, in the
    /// order of `PathBucket.allCases`. A parent that could not be read, or that started after the child (its pid had
    /// changed hands), counts as `notIdentified`.
    var parentBucket: [UInt64] = Array(repeating: 0, count: PathBucket.allCases.count)
    /// Of those, the parents that started after the child.
    var parentReplaced: UInt64 = 0
    /// Flows with no parent to read: the flow's process was not the app's, or its start was not read at flow time.
    var parentUnknown: UInt64 = 0
    /// Flows whose path starts with `/System/`. In `otherApple`, these are the flows that fell to the `/System/`
    /// catch-all; the next three count shapes among them (ruling D2; `PathShapes`).
    var systemPath: UInt64 = 0
    /// Of the `/System/` flows, those whose path holds `/WebKit.framework/`.
    var systemPathWithWebKitFramework: UInt64 = 0
    /// Of the `/System/` flows, those whose path holds `/Cryptexes/`.
    var systemPathWithCryptexes: UInt64 = 0
    /// Of the `/System/` flows, those whose path's last component begins `com.apple.WebKit.`.
    var systemPathWithWebKitProcessName: UInt64 = 0
}

/// The flow table, at the moment of a snapshot.
struct TableStats: ReportRecord {
    var capacity: UInt64 = 0
    var entries: UInt64 = 0
    var inserted: UInt64 = 0
    var duplicates: UInt64 = 0
    /// Flows that found no room, so their close cannot be matched.
    var full: UInt64 = 0
    var removed: UInt64 = 0
    var longestProbe: UInt64 = 0
}

/// The background identifier's work (question 5).
struct IdentifierStats: ReportRecord {
    var passes: UInt64 = 0
    var records: UInt64 = 0
    var largestBatch: UInt64 = 0
    var cacheHits: UInt64 = 0
    var cacheMisses: UInt64 = 0
    var cacheEvictions: UInt64 = 0
    var pathRead: UInt64 = 0
    var pathGone: UInt64 = 0
    var pathDenied: UInt64 = 0
    var pathOtherError: UInt64 = 0
    var pathOtherLastErrno: Int64 = 0
    /// The pid belonged to another process by the time it was identified.
    var replacedBeforeIdentified: UInt64 = 0
    var recheckFailed: UInt64 = 0
    /// Paths of parents read, and parents whose start or path could not be read.
    var parentPathRead: UInt64 = 0
    var parentFailed: UInt64 = 0
    var parentCacheHits: UInt64 = 0
    /// Flows whose process was not counted in its bucket's `distinctProcesses` because the set of them was full.
    var distinctNotCounted: UInt64 = 0
}

/// The flow-time identifier's work in `handleNewFlow` (finding F1; rulings C2, C3, D7).
struct FlowTimeStats: ReportRecord {
    /// The cache's slots, and the processes it holds at the snapshot.
    var capacity: UInt64 = 0
    var entries: UInt64 = 0
    /// Lookups the cache answered.
    var hits: UInt64 = 0
    /// Lookups it did not: each is a path read, or `busy`.
    var misses: UInt64 = 0
    /// Entries replaced to make room.
    var evictions: UInt64 = 0
    /// Paths read and classified, including `replaced` and `notConfirmed` ones.
    var pathRead: UInt64 = 0
    /// Read, but the start could not be read on both sides of the path read, so the answer was used for the flow and
    /// not cached.
    var notConfirmed: UInt64 = 0
    /// The start changed across the path read: the pid changed hands, and the flow is `notIdentified`.
    var replaced: UInt64 = 0
    /// `proc_pidpath` failed: the process had gone (`ESRCH`), the read was refused (`EPERM`), or another error, whose
    /// last `errno` is kept. A failure is never cached; the background pass tries again.
    var pathGone: UInt64 = 0
    var pathDenied: UInt64 = 0
    var pathOtherError: UInt64 = 0
    var pathOtherLastErrno: Int64 = 0
    /// Misses not read because another call held the path buffer; left to the background pass.
    var busy: UInt64 = 0
}

/// How many calls of `handleNewFlow` ran at once (ruling D8).
struct NewFlowCallStats: ReportRecord {
    /// The most calls running at the same moment, this one counted. 1 means the calls never overlapped.
    var peakInFlight: UInt64 = 0
    /// Calls that began while another was running.
    var overlapping: UInt64 = 0
}

/// A latency histogram in a report: counts by powers of two of nanoseconds, and a few quantiles read from them.
struct HistogramRecord: ReportRecord {
    var count: UInt64 = 0
    var sumNs: UInt64 = 0
    var maxNs: UInt64 = 0
    /// Each quantile is the top of the power-of-two bucket it falls in: an upper bound, not an exact value.
    var p50Ns: UInt64 = 0
    var p90Ns: UInt64 = 0
    var p99Ns: UInt64 = 0
    var p999Ns: UInt64 = 0
    /// Bucket 0 holds zero; bucket `n` holds values from 2^(n-1) to 2^n - 1; the last holds everything above.
    var log2Counts: [UInt64] = []
}
