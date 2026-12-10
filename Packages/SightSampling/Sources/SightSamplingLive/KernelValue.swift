// SPDX-License-Identifier: Apache-2.0

import Darwin

/// The only `sysctl(3)` values the live readers read (`<sys/sysctl.h>`): one process's kernel record, and the system's
/// limit on processes.
///
/// The one call to `sysctl` in the live readers is here, and it takes one of these cases, never a number, so no code
/// can ask the kernel for a process's arguments or environment (`KERN_PROCARGS2`), or for anything else, by its
/// number. `Scripts/check-imports.swift` holds the live target to that: `sysctl` is called in this file only, once,
/// and this file writes no number but zero and names no constant but the four below.
enum KernelValue {
    /// One process's record (`CTL_KERN`, `KERN_PROC`, `KERN_PROC_PID` and its pid): a `struct kinfo_proc`.
    case process(Int32)

    /// The system's limit on processes (`CTL_KERN`, `KERN_MAXPROC`): an `Int32`.
    case maximumProcesses

    /// The name the call is given.
    var name: [Int32] {
        switch self {
        case let .process(pid): [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        case .maximumProcesses: [CTL_KERN, KERN_MAXPROC]
        }
    }

    /// The error number a failed call set.
    struct Failure: Error, Equatable {
        var code: Int32
    }

    /// Reads the value into `bytes`: how many bytes the call wrote, at most `bytes.count`, or the error number it set.
    func read(into bytes: UnsafeMutableRawBufferPointer) -> Result<Int, Failure> {
        var name = name
        var size = bytes.count
        errno = 0
        // The call writes into `bytes`, at most `size` bytes, and says in `size` how many it wrote.
        let result = name.withUnsafeMutableBufferPointer { mib in
            sysctl(mib.baseAddress, u_int(mib.count), bytes.baseAddress, &size, nil, 0)
        }
        return result == 0 ? .success(size) : .failure(Failure(code: errno))
    }
}
