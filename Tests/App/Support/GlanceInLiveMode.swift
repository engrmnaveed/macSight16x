// SPDX-License-Identifier: Apache-2.0

import SightPresentation
import SightVitals
import Testing

/// Glance as the app makes it in live mode, under an item that is in no menu bar, over a Mac that gives no reading.
///
/// The wiring is live and never started: it has no vitals source and no per-process sampler, so nothing of the Mac that
/// runs the tests is read. What opens the store fails the test if it is called.
@MainActor
final class GlanceInLiveMode {
    let item = ItemInNoBar()
    let controller: GlanceController
    /// What is told of what Glance shows. The app's delegate keeps it and the presenter: Glance itself keeps neither.
    let board: AttentionBoard
    /// What the feeds of the app are made from. The Now section's are made from the same one (`NowInTheWindow`).
    let wiring: VitalsWiring
    private let presenter: MeterPresenter<ItemInNoBar>

    init() {
        wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [] },
            makeLiveProcesses: { nil },
            storeSession: { _, _ in Issue.record("a wiring that never started opened the store") }
        )
        presenter = MeterPresenter(display: item, isDemo: false, increasedContrast: false)
        board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        controller = GlanceController(
            wiring: wiring, presenter: presenter, board: board, agents: nil, statusItem: item
        )
    }

    /// Clicks the item, and returns once Glance has opened.
    func open() async {
        item.onPrimaryClick?()
        await controller.latest?.value
    }
}
