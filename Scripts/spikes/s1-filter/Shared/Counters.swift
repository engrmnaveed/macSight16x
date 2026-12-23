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
    /// The statistics reports that name a flow (piece E3): those with counts in either direction, and those without.
    var statisticsWithBytes: UInt64 = 0
    var statisticsWithoutBytes: UInt64 = 0
    /// Of both, those of a flow the table did not hold: it started before the filter, found the table full, or had
    /// closed.
    var statisticsNotHeld: UInt64 = 0
    /// Of both, those of a flow the table held that no verdict asked reports of. Expected to stay zero.
    var statisticsNotAsked: UInt64 = 0
    /// The closes without counts of flows the table held, in three parts that add up to them; the rest of
    /// `closedWithoutBytes` are closes of flows it did not hold. First, those of a flow whose earlier statistics report
    /// had given counts: what the flow had carried by then is known, and the close did not say it.
    var closedWithoutBytesAfterStatistics: UInt64 = 0
    /// Those of a flow whose reports were asked for, and of which none had come with counts.
    var closedWithoutBytesNoStatistics: UInt64 = 0
    /// Those of a flow no verdict asked reports of.
    var closedWithoutBytesNotAsked: UInt64 = 0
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
    var outboundTCP: UInt64 = 0
    var outboundUDP: UInt64 = 0
    var outboundTCPWithName: UInt64 = 0
    var outboundUDPWithName: UInt64 = 0
    var outboundWithIPLiteral: UInt64 = 0
    var loopback: UInt64 = 0
    /// Flows by remote port class, of any transport.
    var ports = PortClassCounts()
    /// The UDP flows among them, by remote port class (piece E2): with `ports`, the share of the flows to port 443 that
    /// are UDP, QUIC's, is `udpPorts.https` over `ports.https`. No byte of a flow is read for it.
    var udpPorts = PortClassCounts()
    /// When the flow's process was not the app, the bucket of that process: one count per bucket, in the order of
    /// `PathBucket.allCases`.
    var viaProcessBucket: [UInt64] = Array(repeating: 0, count: PathBucket.allCases.count)
    /// Flows whose bucket the flow-time identifier gave, from its cache, in `handleNewFlow`. The others were put here
    /// by the pass once a second, from the background reader's answer; a flow it had none for is `notIdentified`.
    var bucketAtFlowTime: UInt64 = 0
    /// Distinct processes (pid and pid version) among this bucket's flows since the last reset, as far as the
    /// identifier's set of them has room (`IdentifierStats.distinctNotCounted`).
    var distinctProcesses: UInt64 = 0
    /// Flows whose path starts with `/System/`, in whatever bucket; the next three count shapes among them (ruling D2;
    /// `PathShapes`). In `otherApple`, these are the flows that fell to the `/System/` catch-all.
    var systemPath: UInt64 = 0
    /// Of the `/System/` flows, those whose path holds `/WebKit.framework/`. Always zero in `otherApple`: the WebKit
    /// rule takes every such path first, so read this count in the `webKit` bucket.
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

/// The background pass's work (question 5). It reads no process: it takes the background reader's answers.
struct IdentifierStats: ReportRecord {
    var passes: UInt64 = 0
    var records: UInt64 = 0
    var largestBatch: UInt64 = 0
    /// Processes of flows the flow-time cache missed that the reader had identified, so the pass found them in its own
    /// cache of the reader's answers.
    var cacheHits: UInt64 = 0
    /// Processes the reader had no answer for (gone, replaced, unconfirmed, refused, or never queued): their flows are
    /// `notIdentified`, and nothing is read.
    var cacheMisses: UInt64 = 0
    var cacheEvictions: UInt64 = 0
    /// Flows whose process was not counted in its bucket's `distinctProcesses` because the set of them was full.
    var distinctNotCounted: UInt64 = 0
}

/// The flow-time identifier's work in `handleNewFlow` (finding F1; rulings D7, G1, K1): cache lookups, and the queue
/// for the background reader. No process is read here.
struct FlowTimeStats: ReportRecord {
    /// The cache's slots, and the processes it holds at the snapshot.
    var capacity: UInt64 = 0
    var entries: UInt64 = 0
    /// Lookups the cache answered.
    var hits: UInt64 = 0
    /// Lookups it did not: each is `queued` or `queueFull`.
    var misses: UInt64 = 0
    /// Misses put in the queue for the background reader.
    var queued: UInt64 = 0
    /// Misses that found the queue full: not read, unless another flow of the same process found room.
    var queueFull: UInt64 = 0
    /// The queue's slots.
    var queueCapacity: UInt64 = 0
    /// Answers the background reader confirmed and put in the cache.
    var learned: UInt64 = 0
    /// Entries replaced to make room.
    var evictions: UInt64 = 0
}

/// The background reader's work (rulings G3, K2, K5): what became of the processes the flow-time cache did not know.
struct QueuedReadStats: ReportRecord {
    /// How often the reader's timer fires, in milliseconds (`BackgroundWork.readerIntervalMs`): a constant, reported
    /// so that a report says what it was measured with.
    var timerIntervalMs = UInt64(BackgroundWork.readerIntervalMs)
    /// Times the reader ran: on its timer, or at the start of the pass once a second.
    var runs: UInt64 = 0
    /// Of those, the runs that found the queue empty: the timer's idle cost.
    var emptyRuns: UInt64 = 0
    /// Entries taken from the queue, and the most in one run.
    var taken: UInt64 = 0
    var largestRun: UInt64 = 0
    /// The last `errno` of the path reads that failed with an error other than `ESRCH` and `EPERM`.
    var otherLastErrno: Int64 = 0
    /// The entries by the class of their process's short name, one record per class in the order of
    /// `ShortName.allCases`.
    var byName: [ShortNameOutcomes] = ShortName.allCases.map { ShortNameOutcomes(name: $0) }
}

/// What became of the entries of one class of short name. Every entry is counted in `taken` and in exactly one of the
/// others. The first entry for a process is read, and gives `identified`, `notConfirmed`, `replaced`, `gone`, `denied`
/// or `otherError`; a later entry for the same process gives `alreadyKnown` or `alreadySettled` and is not read. So the
/// six counts after the first two are counts of processes (as far as the reader's memory of 512 settled ones goes). The
/// class comes from the reader's first start read of the process, so an entry that was not read, or whose process had
/// gone by that read, is counted under `notRead`.
struct ShortNameOutcomes: ReportRecord {
    var name: ShortName
    var taken: UInt64 = 0
    /// Identified by the time its turn came, by an earlier entry or the pass once a second: not read.
    var alreadyKnown: UInt64 = 0
    /// An earlier entry for the same process was read and gave no answer: not read again.
    var alreadySettled: UInt64 = 0
    /// The path was read and the start was the same on both sides: identified, and cached.
    var identified: UInt64 = 0
    /// The path was read, but the start could not be read on both sides: counted, not cached.
    var notConfirmed: UInt64 = 0
    /// The start changed across the read: the pid had changed hands. Not cached.
    var replaced: UInt64 = 0
    /// Gone: the reader's first start read, or the path read, found no process (`ESRCH`).
    var gone: UInt64 = 0
    /// The path read was refused (`EPERM`).
    var denied: UInt64 = 0
    /// The path read failed with another error (`QueuedReadStats.otherLastErrno`).
    var otherError: UInt64 = 0
}

/// The data callbacks' work in a data mode (piece E1): their calls, the answers they gave, and the bytes they were
/// shown, by the remote port's class. No byte is read: a chunk is counted by its length. The bytes by bucket are in
/// `FilterSnapshot.dataInboundBytesByBucket` and `dataOutboundBytesByBucket`.
struct DataCallbackStats: ReportRecord {
    /// New flows given a data verdict (`WatchVerdict.watchData`); every other new flow was allowed outright.
    var newFlowsWatched: UInt64 = 0
    var inboundCalls: UInt64 = 0
    var outboundCalls: UInt64 = 0
    var inboundCompleteCalls: UInt64 = 0
    var outboundCompleteCalls: UInt64 = 0
    /// Calls of the first two for a flow the table did not hold (it found the table full): its port class and bucket
    /// are not known, so its chunk's bytes are in the totals alone, and the rest of the flow is allowed.
    var flowNotHeld: UInt64 = 0
    /// Chunks passed whole, with the next bytes asked for (`DataStep.passAll`).
    var passedAll: UInt64 = 0
    /// Answers that allowed the rest of a flow (`DataStep.allowRest`): every complete callback's, and a chunk's when
    /// the mode in force no longer watched it.
    var allowedRest: UInt64 = 0
    /// The longest chunk the filter was shown, in bytes.
    var largestChunk: UInt64 = 0
    /// Every byte the filter was shown, each way.
    var inboundBytes: UInt64 = 0
    var outboundBytes: UInt64 = 0
    /// The bytes of the flows the table held, by the remote port's class.
    var inboundBytesByPort = PortClassCounts()
    var outboundBytesByPort = PortClassCounts()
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
