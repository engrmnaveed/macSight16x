// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightSampling rule in Scripts/check-imports.swift, read as the pure target's code, which
// fails unless it refuses exactly the lines marked `expect` below. This file is never built: no target or package
// includes Scripts/. Unmarked lines must pass: the modules the pass may import, what it may use, and imports and calls
// only in comments or strings.

import Darwin // expect: refused
@preconcurrency import Dispatch // expect: refused
import Foundation
import os.log // expect: refused
import SightActorsCore
import SightCore
import SightNet
import SightSamplingLive // expect: refused
import SightStore // expect: refused
@testable import SightVitals // expect: refused
import struct Synchronization.Mutex // expect: refused

// import Darwin
/* import Darwin */

let example = """
import Darwin
"""

// `import Foundation` reaches all of these; the pass may use none of them.
let pids = proc_listpids(1, 0, nil, 0) // expect: refused
let now = Date() // expect: refused
let later = Date.now // expect: refused
let clock = ContinuousClock() // expect: refused
let limit = sysctl(nil, 0, nil, nil, nil, 0) // expect: refused
let own = getpid() // expect: refused
let events = kqueue() // expect: refused
let queue = DispatchQueue(label: "example") // expect: refused
let id = UUID() // expect: refused
let roll = Int.random(in: 0 ... 9) // expect: refused
let files = FileManager.default // expect: refused
let seconds = time(nil) // expect: refused
// swiftlint:disable legacy_random
let chance = arc4random() // expect: refused
let die = arc4random_uniform(6) // expect: refused
// swiftlint:enable legacy_random
let bytes = try? Data(contentsOf: URL(filePath: "/opt/example/data")) // expect: refused
let text = try? String(contentsOf: URL(filePath: "/opt/example/text"), encoding: .utf8) // expect: refused
let used = getrusage(0, &usage) // expect: refused
@_silgen_name("example_call") let declared: Int // expect: refused
let wall = Foundation.time(nil) // expect: refused
let ticks = clock() // expect: refused
let stream = fopen("/opt/example/data", "r") // expect: refused
let descriptor = open("/opt/example/data", O_RDONLY) // expect: refused
let qualified = Darwin.open("/opt/example/data", O_RDONLY) // expect: refused

// The clock and chance by other names, and C functions taken as a value or called through parentheses where the
// spelling shows their name.
let then = NSDate() // expect: refused
let soon = Date(timeIntervalSinceNow: 5) // expect: refused
let reference = Date.timeIntervalSinceReferenceDate // expect: refused
let other = NSUUID() // expect: refused
// swiftformat:disable:next redundantInit
let fresh = UUID.init() // expect: refused
// swiftlint:disable legacy_random
let rolled = random() // expect: refused
let small = rand() // expect: refused
let unit = drand48() // expect: refused
// swiftlint:enable legacy_random
let wallClock = Darwin.time // expect: refused
// swiftformat:disable:next redundantParens
let called = (time)(nil) // expect: refused
// swiftformat:disable:next redundantParens
let ticked = (clock)() // expect: refused
let parsed = XMLParser(contentsOf: URL(filePath: "/opt/example/data.xml")) // expect: refused
let reader = Foundation.open // expect: refused

// What the pass may use: values given to it, and Foundation's plain types.
let instant = moment.timeIntervalSinceReferenceDate
let since = moment.timeIntervalSince(base)
let base = UUID(uuidString: "5A3F0000-0000-4000-8000-000000000000")
let moment = Date(timeIntervalSince1970: 0)
let span: Duration = .seconds(5)
let words = "proc_listpids(), Date(), time(nil) and getpid() in a string are not calls"
var joined: [Int] = []
let appended: Void = joined.append(contentsOf: [1, 2])
let slot = LookStart(time: span).time(after: span)
func time(after span: Duration) -> Duration {
    span
}

func clock(after span: Duration) -> Duration {
    span
}

func open(_ span: Duration) -> Duration {
    span
}

let reopened = slot.open(span)
