// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightPresentation
import SightStore
import SightVitals

/// The vitals history store as the app runs it, live only (docs/engineering/store.md).
///
/// Opened off the main actor in Application Support, in a folder named for the app's bundle identifier; fed from the
/// sampler once a minute; published for the charts to read once open; closed when the app quits. If it cannot be
/// opened, one log line names the failure's case and nothing else, and the app runs without history: the meter and the
/// last hour do not need it, and the charts say that history could not be opened.
enum HistoryStore {
    private static var log: SightLog {
        SightLog(.app)
    }

    /// Opens the store, puts it in `history` for the charts, feeds it from `provider` until the task is cancelled,
    /// then takes it out of `history` and closes it. `VitalsWiring` runs it in a task of its own, never in demo mode,
    /// and closes `history` once it returns, so a store that did not open reads as closed.
    @Sendable
    static func session(reading provider: any VitalsProvider, publishing history: VitalsHistoryHandle) async {
        let folder: URL
        do {
            folder = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: false
            )
        } catch {
            log.error("No Application Support folder: running without history")
            return
        }
        let store: MetricsStore
        do {
            store = try await MetricsStore.open(at: VitalsWiring.storeLocation(inApplicationSupport: folder))
        } catch {
            log.error("The history store did not open (\(error, privacy: .public)): running without history")
            return
        }
        history.open(store)
        await store.run(reading: provider)
        // Taken away before it closes, so no chart reads a closing store.
        history.close()
        await store.close()
    }
}
