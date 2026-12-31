// SPDX-License-Identifier: Apache-2.0

/// A set of sample processes. The snapshot groups them by the same rule as a live pass.
struct SampleApp: Sendable {
    let processes: [SampleUse]

    /// An app whose processes' paths are relative to its bundle.
    init(in bundle: String, _ processes: [SampleUse]) {
        self.init(processes: processes.map { $0.inside(bundle) })
    }

    /// A process of its own: a tool outside any app.
    init(lone process: SampleUse) {
        self.init(processes: [process])
    }

    init(processes: [SampleUse]) {
        self.processes = processes
    }
}
