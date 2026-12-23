// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightFlows rule in Scripts/check-imports.swift (`PureModelCheck`), read as the package's
// code, which fails unless it refuses exactly the lines marked `expect` below. This file is never built: no target or
// package includes Scripts/. Unmarked lines must pass: the modules the flow model may import, what it may use, and
// imports and calls only in comments or strings.

import AppKit // expect: refused
import Darwin // expect: refused
import Foundation
import GRDB // expect: refused
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain // expect: refused
import SightNet
import SightPolicy // expect: refused
import SightSampling // expect: refused
import SightStore // expect: refused
import SwiftUI // expect: refused

// import GRDB
/* import SightStore */

let example = """
import SwiftUI
"""

// `import Foundation` reaches all of these; the flow model may use none of them. Time is given to it.
let now = Date() // expect: refused
let clock = ContinuousClock() // expect: refused
let id = UUID() // expect: refused
let bytes = try? Data(contentsOf: URL(filePath: "/opt/example/data")) // expect: refused
let files = FileManager.default // expect: refused
let info = ProcessInfo.processInfo // expect: refused
let queue = DispatchQueue(label: "example") // expect: refused
let roll = Int.random(in: 0 ... 9) // expect: refused
let stream = fopen("/opt/example/data", "r") // expect: refused
let descriptor = open("/opt/example/data", O_RDONLY) // expect: refused
let seconds = time(nil) // expect: refused

// What the flows rule refuses beyond the sampling provider's pure list: the clock, chance and files by the names
// Swift and Foundation give them.
let instant: Date = .now // expect: refused
let continuous: ContinuousClock.Instant = .continuous.now // expect: refused
let suspending = SuspendingClock.Instant.suspending // expect: refused
let waited: Void = try await Task.sleep(for: .seconds(1)) // expect: refused
let picked = [1, 2, 3].randomElement() // expect: refused
var order = [1, 2, 3]
let shuffledOnce: Void = order.shuffle() // expect: refused
let reordered = order.shuffled() // expect: refused
let bundled = Bundle.main // expect: refused
let wrapper = try? FileWrapper(url: URL(filePath: "/opt/example/data")) // expect: refused
let arguments = CommandLine.arguments // expect: refused
let here = URL.currentDirectory() // expect: refused
let home = URL.homeDirectory // expect: refused
let scratch = URL.temporaryDirectory // expect: refused
let reachable = try? URL(filePath: "/opt/example/data").checkResourceIsReachable() // expect: refused
let shown = moment.formatted() // expect: refused

// What the flow model may use: values given to it, and Foundation's plain types.
let moment = Date(timeIntervalSince1970: 0)
let later = moment.addingTimeInterval(5)
let base = UUID(uuidString: "5A3F0000-0000-4000-8000-000000000000")
let span: Duration = .seconds(5)
let words = "Date(), UUID() and FileManager in a string are not calls"
