// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// One app of the sample list, or one process outside any app, and its processes.
struct SampleApp: Sendable {
    /// What the row says.
    let name: String
    /// The bundle's path, or `nil` for a process that is in no bundle and is a group of its own.
    let bundle: String?
    let processes: [SampleUse]

    /// An app whose processes' paths are relative to its bundle.
    init(_ name: String, in bundle: String, _ processes: [SampleUse]) {
        self.init(name: name, bundle: bundle, processes: processes.map { $0.inside(bundle) })
    }

    /// A process of its own: a tool outside any app.
    init(lone process: SampleUse) {
        self.init(name: process.name, bundle: nil, processes: [process])
    }

    init(name: String, bundle: String?, processes: [SampleUse]) {
        self.name = name
        self.bundle = bundle
        self.processes = processes
    }

    /// The bundle as a snapshot names it, or `nil` for a process of its own.
    var appBundle: AppBundle? {
        bundle.map { AppBundle(path: ObservedString($0), name: ObservedString(name)) }
    }
}
