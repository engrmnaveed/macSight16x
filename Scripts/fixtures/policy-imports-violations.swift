// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightPolicy rule in Scripts/check-imports.swift (`PureModelCheck`), read as the
// package's code, which fails unless it refuses exactly the lines marked `expect` below. This file is never built: no
// target or package includes Scripts/. Unmarked lines must pass: the modules the policy may import, what it may use,
// and imports and calls only in comments or strings.

import AppKit // expect: refused
import Darwin // expect: refused
import Foundation
import GRDB // expect: refused
import SightActorsCore
import SightActorsSessions // expect: refused
import SightCore
import SightExplain // expect: refused
import SightFlows // expect: refused
import SightNet
import SightSampling // expect: refused
import SightStore // expect: refused
import SwiftUI // expect: refused

// import GRDB
/* import SightFlows */

let example = """
import SightFlows
"""

// `import Foundation` reaches all of these; the evaluator may use none of them. The moment is given to it.
let now = Date() // expect: refused
let clock = ContinuousClock() // expect: refused
let id = UUID() // expect: refused
let bytes = try? Data(contentsOf: URL(filePath: "/opt/example/table")) // expect: refused
let files = FileManager.default // expect: refused
let info = ProcessInfo.processInfo // expect: refused
let queue = DispatchQueue(label: "example") // expect: refused
let roll = Int.random(in: 0 ... 9) // expect: refused
let stream = fopen("/opt/example/table", "r") // expect: refused
let descriptor = open("/opt/example/table", O_RDONLY) // expect: refused
let created = open(path(of: table, in: folder()), O_CREAT | O_WRONLY, mode_t(0o600)) // expect: refused
let seconds = time(nil) // expect: refused

// What the rule for the pure model packages refuses beyond the sampling provider's pure list.
let instant: Date = .now // expect: refused
let continuous: ContinuousClock.Instant = .continuous.now // expect: refused
let suspending = SuspendingClock.Instant.suspending // expect: refused
let waited: Void = try await Task.sleep(for: .seconds(1)) // expect: refused
let picked = [1, 2, 3].randomElement() // expect: refused
var order = [1, 2, 3]
let shuffledOnce: Void = order.shuffle() // expect: refused
let reordered = order.shuffled() // expect: refused
let bundled = Bundle.main // expect: refused
let wrapper = try? FileWrapper(url: URL(filePath: "/opt/example/table")) // expect: refused
let arguments = CommandLine.arguments // expect: refused
let here = URL.currentDirectory() // expect: refused
let home = URL.homeDirectory // expect: refused
let scratch = URL.temporaryDirectory // expect: refused
let reachable = try? URL(filePath: "/opt/example/table").checkResourceIsReachable() // expect: refused
let shown = moment.formatted() // expect: refused

// What the policy may use: values given to it, and Foundation's plain types.
let moment = Date(timeIntervalSince1970: 0)
let rule = UUID(uuidString: "5A3F0000-0000-4000-8000-000000000000")
let expiry: Duration = .seconds(3600)
var table: [UInt8] = []
table.append(contentsOf: [1, 2])
let words = "Date(), UUID() and FileManager in a string are not calls"

/// A type's own method named `open`, called from inside the type with its one argument.
struct Holds {
    var waiting: [Hold] = []

    mutating func take(_ flow: Flow) {
        open(Hold(id: flow.id, terms: Terms(for: flow, latest: max(flow.paused, 0))))
    }

    private mutating func open(_ hold: Hold) {
        waiting.append(hold)
    }
}
