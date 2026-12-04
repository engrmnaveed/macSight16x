// SPDX-License-Identifier: Apache-2.0

/// Why a read of the memory figures failed: which call, and the code it returned.
enum MemoryReadFailure: Error, Sendable, Hashable {
    /// `host_statistics64` returned this error, or 0 when it filled fewer fields than the source reads.
    case vmStatistics(Int32)
    /// `host_page_size` returned this error, or 0 when it gave a size of zero.
    case pageSize(Int32)
    /// `sysctl` for `hw.memsize` failed with this `errno`, or 0 when it gave no usable size.
    case physicalMemory(Int32)

    /// The call that failed, for the log.
    var call: StaticString {
        switch self {
        case .vmStatistics: "host_statistics64"
        case .pageSize: "host_page_size"
        case .physicalMemory: "sysctl hw.memsize"
        }
    }

    /// The code the call returned, for the log.
    var code: Int32 {
        switch self {
        case let .vmStatistics(code), let .pageSize(code), let .physicalMemory(code): code
        }
    }
}
