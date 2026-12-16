// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightFlows rule in Scripts/check-imports.swift (`FlowsCheck`), read as the package's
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
let seconds = time(nil) // expect: refused

// What the flow model may use: values given to it, and Foundation's plain types.
let moment = Date(timeIntervalSince1970: 0)
let later = moment.addingTimeInterval(5)
let base = UUID(uuidString: "5A3F0000-0000-4000-8000-000000000000")
let span: Duration = .seconds(5)
let words = "Date(), UUID() and FileManager in a string are not calls"
