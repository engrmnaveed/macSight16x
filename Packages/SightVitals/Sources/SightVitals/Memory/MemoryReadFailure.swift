// SPDX-License-Identifier: Apache-2.0

/// Why a read of the memory figures failed: which call, and the code it returned.
enum MemoryReadFailure: Error, Sendable, Hashable {
    /// `host_statistics64` filled fewer fields than the source reads: this kernel does not have them.
    case fieldsMissing
    /// `host_statistics64` returned this error.
    case vmStatistics(Int32)
    /// `host_page_size` returned this error, or 0 when it gave a size of zero.
    case pageSize(Int32)
    /// `sysctl` for `hw.memsize` failed with this `errno`, or 0 when it gave no usable size.
    case physicalMemory(Int32)

    /// Whether the interface the source reads is missing on this Mac, rather than one call having failed.
    var isInterfaceMissing: Bool {
        self == .fieldsMissing
    }

    /// The call that failed, for the log.
    var call: StaticString {
        switch self {
        case .fieldsMissing, .vmStatistics: "host_statistics64"
        case .pageSize: "host_page_size"
        case .physicalMemory: "sysctl hw.memsize"
        }
    }

    /// The code the call returned, for the log. 0 when the call worked but gave too little.
    var code: Int32 {
        switch self {
        case .fieldsMissing: 0
        case let .vmStatistics(code), let .pageSize(code), let .physicalMemory(code): code
        }
    }
}
