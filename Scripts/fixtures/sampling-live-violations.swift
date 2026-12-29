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

// No program started and no file opened: each is a way round the seams to arguments, environment values and files.
let spawned = posix_spawn(&child, "/opt/example/bin/tool", nil, nil, nil, nil) // expect: refused
let piped = popen("example", "r") // expect: refused
let task = Process() // expect: refused
let shell = system("example") // expect: refused
let stream = fopen("/opt/example/data", "r") // expect: refused
let descriptor = open("/opt/example/data", O_RDONLY) // expect: refused
let qualified = Darwin.open("/opt/example/data", O_RDONLY) // expect: refused
let handle = FileHandle(forReadingAtPath: "/opt/example/data") // expect: refused
let files = FileManager.default // expect: refused
let bytes = try? Data(contentsOf: URL(filePath: "/opt/example/data")) // expect: refused

// No other way to a file: a property list, an XML document, a bundle, a folder, a link, a new file, shared memory.
let plist = NSDictionary(contentsOf: URL(filePath: "/opt/example/data.plist")) // expect: refused
let array = NSArray(contentsOfFile: "/opt/example/data.plist") // expect: refused
let parser = XMLParser(contentsOf: URL(filePath: "/opt/example/data.xml")) // expect: refused
let inferred: Data? = try? .init(contentsOf: URL(filePath: "/opt/example/data")) // expect: refused
let bundle = Bundle(path: "/Applications/Example.app") // expect: refused
let folder = opendir("/opt/example") // expect: refused
let walk = fts_open(&paths, FTS_PHYSICAL, nil) // expect: refused
let target = readlink("/opt/example/link", &buffer, 64) // expect: refused
let created = creat("/opt/example/new", 0o600) // expect: refused
let shared = shm_open("example", O_RDONLY) // expect: refused

// No connection: the live readers make none.
let session = URLSession.shared // expect: refused
let joined = connect(descriptor, &address, size) // expect: refused

// A refused function taken as a value, or called through parentheses, where its spelling shows its name.
let opener = Darwin.open // expect: refused
let bare = open // expect: refused
let runner = Darwin.system // expect: refused
let check = AppleAnchorCheck.validity // expect: refused
let whole = AppleAnchorCheck.check // expect: refused
// swiftformat:disable:next redundantParens
let reopened = (open)("/opt/example/data", O_RDONLY) // expect: refused

// The validity check is given a call of its own only in tests; the product uses the system's.
let checked = AppleAnchorCheck.validity(of: guest, checkValidity: { _, _, _ in 0 }) // expect: refused
let trailing = AppleAnchorCheck.validity(of: guest) { _, _, _ in 0 } // expect: refused
let named = AppleAnchorCheck.check(pid: 1, checkValidity: { _, _, _ in 0 }) // expect: refused
let after = AppleAnchorCheck.check(pid: 1) { _, _, _ in 0 } // expect: refused
let checkValidity: ValidityCall = { _, _, _ in 0 } // expect: refused
let plain = AppleAnchorCheck.check(pid: 1)
let handedDown = validity(of: guest, against: .applesOwn, checkValidity: checkValidity)

// Nor is the check of an app on the disk.
let file = AppleAnchorCheck.app(at: url, checkFileValidity: { _, _, _ in 0 }) // expect: refused
let fileTrailing = AppleAnchorCheck.app(at: url) { _, _, _ in 0 } // expect: refused
let fileNamed = fileValidity(of: code, against: .applesOwn, checkFileValidity: always) // expect: refused
let checkFileValidity: FileValidityCall = { _, _, _ in 0 } // expect: refused
let fileCheck = AppleAnchorCheck.app // expect: refused
let filePlain = AppleAnchorCheck.app(at: url)
let fileHandedDown = fileValidity(of: code, against: .applesOwn, checkFileValidity: checkFileValidity)

let socket = proc_pidfdinfo(1, 3, PROC_PIDFDSOCKETINFO, &info, size)
let record = reader.socket(of: 1, descriptor: 3)
let kept = info.validity

/// In a comment, KERN_PROCARGS2, sysctl and getenv are not calls.
let words = "KERN_PROCARGS2, sysctl and getenv in a string are not calls"
