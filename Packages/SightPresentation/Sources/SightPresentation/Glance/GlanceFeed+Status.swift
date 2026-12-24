// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

public extension GlanceFeed {
    /// Takes whether the hold prompt's window stands, so that the header never says that all is quiet beside it: it
    /// says "One thing needs you now." from the turn the window comes to the turn it goes.
    ///
    /// The queue behind the prompt can hold more than one, and knows whose they are and when only a notice is left in
    /// the window. It tells none of it yet, so one thing is said for as long as the window stands, until the piece that
    /// puts the card in Glance (A4) reads the queue.
    func holdPromptStands(_ stands: Bool) {
        agents.holds = stands ? try? StatusFacts.Holds(count: 1, first: nil) : nil
        sayStatusAgain()
    }
}

extension GlanceFeed {
    /// Words the header again at once, between two builds of the strip: as the agents were read, so that the header
    /// and the rows are of one read, and as a hold prompt comes or goes. It does nothing while no strip shows.
    func sayStatusAgain() {
        guard let shown = model else { return }
        let status = agents.status
        guard status != shown.status else { return }
        model = GlanceVitalsModel(status: status, meter: shown.meter, tiles: shown.tiles, now: shown.now)
    }
}
