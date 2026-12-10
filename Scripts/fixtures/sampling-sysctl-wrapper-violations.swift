// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightSampling rule in Scripts/check-imports.swift, read as the live target's one sysctl
// wrapper (KernelValue.swift), which fails unless it refuses exactly the lines marked `expect` below. This file is
// never built: no target or package includes Scripts/. Unmarked lines must pass: the allowed names, zero, and the one
// call.

import Darwin

enum KernelValue {
    case process(Int32)
    case maximumProcesses
    case arguments(Int32)
    case other(Int32)

    var name: [Int32] {
        switch self {
        case let .process(pid): [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        case .maximumProcesses: [CTL_KERN, KERN_MAXPROC]
        case let .arguments(pid): [CTL_KERN, KERN_PROCARGS2, pid] // expect: refused
        case let .other(pid): [CTL_KERN, 49, pid] // expect: refused
        }
    }

    static let hidden: Int32 = 0x31 // expect: refused
    static let every = KERN_PROC_ALL // expect: refused
    static let none: Int32 = 0

    func read(into bytes: UnsafeMutableRawBufferPointer) -> Int32 {
        var name = name
        var size = bytes.count
        return sysctl(&name, u_int(name.count), bytes.baseAddress, &size, nil, 0)
    }

    func readAgain(into bytes: UnsafeMutableRawBufferPointer) -> Int32 {
        var name = name
        var size = bytes.count
        return sysctl(&name, u_int(name.count), bytes.baseAddress, &size, nil, 0) // expect: refused
    }
}

/// In a comment, KERN_PROCARGS2, 49 and sysctl are not refused.
let words = "KERN_PROCARGS2, 49 and sysctl in a string are not refused"
