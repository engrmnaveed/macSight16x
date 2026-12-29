// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions

/// The agents and the browsers that the app came with: the registry, and Sight's own list of browsers, as the pair they
/// are used in (docs/engineering/actors-and-agents.md §3).
public struct ShippedLists: Sendable {
    /// The registry with the signatures of the own list beside it.
    public let pair: AgentsAndBrowsers

    /// Sight's own list of browsers.
    public let browsers: BrowserCatalog

    /// Reads both from the bytes of the files that the app holds, or gives `nil` where either is not the file this
    /// build was made with. The log says which, and why. There is no using one without the other: with no registry an
    /// agent's work would be nobody's, and with no list of browsers one would be stored.
    public init?(registry: [UInt8], browsers: [UInt8]) {
        let list = DataFileChooser.choose(
            BrowserCatalog.self,
            bundledBytes: browsers,
            compiledDigest: CompiledDigests.browsers,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )
        list.log()
        guard let catalog = list.inUse?.file else { return nil }
        let pair = AgentsAndBrowsers(
            bundledBytes: registry,
            compiledDigest: CompiledDigests.agents,
            accepted: AcceptedDataFiles(),
            bundledBrowsers: catalog.signatures
        )
        pair.agents.log()
        guard pair.agents.inUse != nil else { return nil }
        self.init(pair: pair, browsers: catalog)
    }

    /// Two that a test made up. Nobody else has a way to use a list that did not come with the app.
    init(pair: AgentsAndBrowsers, browsers: BrowserCatalog) {
        self.pair = pair
        self.browsers = browsers
    }
}
