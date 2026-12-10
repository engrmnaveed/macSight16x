// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightSampling rule in Scripts/check-imports.swift, read as code in the live readers'
// folder, which fails unless it refuses exactly the lines marked `expect` below. This file is never built: no target
// or package includes Scripts/. Unmarked lines must pass: what the live readers may import and call.

import AppKit // expect: refused
import Darwin
import Dispatch
import Foundation
import Security
import SightCore
import SightVitals // expect: refused
import Synchronization

// The documented calls the live readers make pass.
let pids = proc_listpids(1, 0, nil, 0)
let started = ContinuousClock.now

// What they never read: arguments and environment values, and the undocumented calls.
let arguments = KERN_PROCARGS2 // expect: refused
let home = getenv("HOME") // expect: refused
let values = ProcessInfo.processInfo.environment // expect: refused
let port = task_name_for_pid // expect: refused
let responsible = responsibility_get_pid_responsible_for_pid // expect: refused
let named = sysctlbyname("kern.example", nil, nil, nil, 0) // expect: refused

/// In a comment, KERN_PROCARGS2 and getenv are not calls.
let words = "KERN_PROCARGS2 and getenv in a string are not calls"
