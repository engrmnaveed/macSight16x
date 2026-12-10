// SPDX-License-Identifier: Apache-2.0

/// One process of the sample list: what it is and what it uses.
struct SampleUse: Sendable {
    let pid: Int32
    let name: String
    let path: String
    /// CPU as a share of the whole Mac's, which is how the System table shows it. The snapshot holds it in cores.
    var share: Double
    /// The memory footprint in bytes.
    let memory: Double
    /// Bytes a second read from storage and written to files.
    let read: Double
    let write: Double
    /// The processor's energy in watts.
    let power: Double
}

extension SampleUse {
    /// How many figures a process is made from.
    static let figureCount = 5

    /// A process from its figures, in the order the sample tables write them: the share of the Mac's CPU, the memory in
    /// bytes, the bytes a second read, the bytes a second written, and the watts. A row with another number of figures
    /// is a mistake in the tables: every figure of it is not a number, which a test refuses.
    init(_ pid: Int32, _ name: String, _ path: String, _ figures: [Double]) {
        let figure = { (index: Int) in figures.count == Self.figureCount ? figures[index] : Double.nan }
        self.init(
            pid: pid,
            name: name,
            path: path,
            share: figure(0),
            memory: figure(1),
            read: figure(2),
            write: figure(3),
            power: figure(4)
        )
    }

    /// The same process with its path inside a bundle, when the path is relative to it.
    func inside(_ bundle: String) -> SampleUse {
        guard !path.hasPrefix("/") else { return self }
        return SampleUse(
            pid: pid,
            name: name,
            path: "\(bundle)/\(path)",
            share: share,
            memory: memory,
            read: read,
            write: write,
            power: power
        )
    }

    /// The same process with another share of the Mac's CPU.
    func withShare(_ share: Double) -> SampleUse {
        var copy = self
        copy.share = share
        return copy
    }
}
