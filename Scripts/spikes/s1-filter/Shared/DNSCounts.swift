// SPDX-License-Identifier: Apache-2.0

/// The inbound data of the flows to port 53 and to port 853, by the bucket the flow-time cache gave each flow
/// (ruling D5, piece E2): the inbound chunks the data callbacks were shown, and their bytes. Counts only: no byte of
/// such a flow is read, only each chunk's length. Held inline, so that a data callback adds to it without allocating;
/// one slot per bucket and the last for the flows whose bucket was not known at flow time (`BucketTotals`).
///
/// The callbacks are called only for the flows a data mode watched, in the directions it watched: these counts fill
/// only while a mode in force watches the inbound data of flows to those ports (today `both256KiB`, with `allFlows`).
struct DNSInboundTotals: Sendable {
    private(set) var dnsCalls = BucketTotals()
    private(set) var dnsBytes = BucketTotals()
    private(set) var dnsOverTLSCalls = BucketTotals()
    private(set) var dnsOverTLSBytes = BucketTotals()

    /// Counts an inbound chunk of `bytes` bytes of a flow to a port of this class, under its bucket; a chunk of a flow
    /// to any other port is not counted here.
    mutating func add(port: PortClass, bucket: PathBucket?, bytes: UInt64) {
        switch port {
        case .dns:
            dnsCalls.add(bucket, 1)
            dnsBytes.add(bucket, bytes)
        case .dnsOverTLS:
            dnsOverTLSCalls.add(bucket, 1)
            dnsOverTLSBytes.add(bucket, bytes)
        case .none, .http, .https, .lab, .other:
            break
        }
    }

    /// One record per bucket, in the order of `PathBucket.allCases`, then one for the flows whose bucket was not known
    /// at flow time. Allocates; never called under the `state` lock.
    var report: [DNSInboundRecord] {
        var buckets: [PathBucket?] = []
        buckets.append(contentsOf: PathBucket.allCases)
        buckets.append(nil)
        return buckets.map { bucket in
            DNSInboundRecord(
                dnsCalls: dnsCalls.total(bucket),
                dnsBytes: dnsBytes.total(bucket),
                dnsOverTLSCalls: dnsOverTLSCalls.total(bucket),
                dnsOverTLSBytes: dnsOverTLSBytes.total(bucket)
            )
        }
    }
}

/// The inbound data of one bucket's flows to port 53 and to port 853, in a report.
struct DNSInboundRecord: ReportRecord {
    /// Inbound chunks of flows to port 53, and their bytes.
    var dnsCalls: UInt64 = 0
    var dnsBytes: UInt64 = 0
    /// Inbound chunks of flows to port 853 (DNS over TLS), and their bytes.
    var dnsOverTLSCalls: UInt64 = 0
    var dnsOverTLSBytes: UInt64 = 0
}
