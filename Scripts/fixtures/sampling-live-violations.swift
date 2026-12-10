// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightSampling rule in Scripts/check-imports.swift, read as code in the live target
// other than its sysctl wrapper, which fails unless it refuses exactly the lines marked `expect` below. This file is
// never built: no target or package includes Scripts/. Unmarked lines must pass: what the live readers may import and
// call.

import AppKit // expect: refused
import Darwin
import Dispatch
import Foundation
import Security
import SightCore
import SightSampling
import SightVitals // expect: refused
import Synchronization

// The documented calls the live readers make pass, and the wrapper is how they read sysctl.
let pids = proc_listpids(1, 0, nil, 0)
let started = ContinuousClock.now
let limit = withUnsafeMutableBytes(of: &count) { KernelValue.maximumProcesses.read(into: $0) }

// What they never read: arguments and environment values, and the undocumented calls.
let arguments = KERN_PROCARGS2 // expect: refused
let home = getenv("HOME") // expect: refused
let values = ProcessInfo.processInfo.environment // expect: refused
let port = task_name_for_pid // expect: refused
let readPort = task_read_for_pid(mach_task_self_, 1, &task) // expect: refused
let responsible = responsibility_get_pid_responsible_for_pid // expect: refused
let named = sysctlbyname("kern.example", nil, nil, nil, 0) // expect: refused
let mib = sysctlnametomib("kern.example", &name, &size) // expect: refused

// No C function declared by hand or looked up by its name, and no sysctl outside the wrapper.
@_silgen_name("getenv") func variable(_ name: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? // expect: refused
let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "getenv") // expect: refused
let direct = sysctl(&name, 3, nil, &size, nil, 0) // expect: refused

/// In a comment, KERN_PROCARGS2, sysctl and getenv are not calls.
let words = "KERN_PROCARGS2, sysctl and getenv in a string are not calls"
