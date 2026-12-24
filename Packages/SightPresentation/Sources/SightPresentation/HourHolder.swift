// SPDX-License-Identifier: Apache-2.0

/// Something that keeps what it read of the sampler's hour, and so has to let go of it when the hour is erased. The
/// wiring tells it (`VitalsWiring.eraseHour()`), since what cannot be seen does not listen to the sampler.
@MainActor
protocol HourHolder: AnyObject {
    /// The hour was erased: nothing read before this may be shown from now on.
    func hourErased()
}

/// The holders the wiring has made, each kept only as long as something else keeps it.
@MainActor
struct HourHolders {
    private struct Entry {
        weak var holder: (any HourHolder)?
    }

    private var entries: [Entry] = []

    /// Adds a holder, and drops those that are gone.
    mutating func add(_ holder: any HourHolder) {
        entries.removeAll { $0.holder == nil }
        entries.append(Entry(holder: holder))
    }

    /// Tells every holder there still is that the hour was erased.
    func tellErased() {
        for entry in entries {
            entry.holder?.hourErased()
        }
    }
}
