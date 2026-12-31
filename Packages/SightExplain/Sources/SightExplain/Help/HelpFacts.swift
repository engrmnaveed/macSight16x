// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightNet

/// What is so of the copy of Sight whose help is shown (M6-04).
///
/// The pages are written for 1.0 whole. A part that a copy does not have, because it is not built yet or because the
/// copy was built from source, is said here, and what the pages say of it is left out. Nothing has a default: whoever
/// makes the pages has to say each.
public struct HelpFacts: Sendable, Hashable {
    /// How Sight looks at connections and at the programs behind them, or `nil` while it does not.
    public let looks: Looks?

    /// Whether it was tried, on a Mac, what a look shows of a proxy and of a VPN. Until it was, what the pages would
    /// say of either is a hypothesis (sampling.md §8), and no copy says it.
    public let hasTriedProxiesAndVPNs: Bool

    /// Whether the window has the section Now.
    public let showsNow: Bool

    /// Whether a first run asks about updates before Sight checks for any.
    public let hasFirstRun: Bool

    /// Where Sight asks for updates, or `nil` for a copy that never does: one built from source. Only a release has an
    /// address (updates.md §3.1), so this says too whether the download page is worth comparing with.
    public let updates: Updates?

    /// Whether Settings has the tab Privacy and data, with what it does.
    public let hasPrivacyAndData: Bool

    /// Whether Sight can uninstall itself.
    public let canUninstall: Bool

    /// Where the meter's rows light another cell.
    public let meter: Meter

    /// Says what is so of a copy.
    public init(
        looks: Looks?,
        hasTriedProxiesAndVPNs: Bool,
        showsNow: Bool,
        hasFirstRun: Bool,
        updates: Updates?,
        hasPrivacyAndData: Bool,
        canUninstall: Bool,
        meter: Meter
    ) {
        self.looks = looks
        self.hasTriedProxiesAndVPNs = hasTriedProxiesAndVPNs
        self.showsNow = showsNow
        self.hasFirstRun = hasFirstRun
        self.updates = updates
        self.hasPrivacyAndData = hasPrivacyAndData
        self.canUninstall = canUninstall
        self.meter = meter
    }
}

public extension HelpFacts {
    /// A Sight that looks at connections every few seconds, as the pages describe it.
    struct Looks: Sendable, Hashable {
        /// The time from one look to the next while no page needs more.
        public let interval: Duration

        /// Takes what the providers of connections and of processes say of themselves in their tables (architecture
        /// §16.4), and the time between two looks while a page that lists connections is open.
        ///
        /// `nil` where a table says anything else than the pages do: that names or amounts are known, that a
        /// connection can be stopped, that other accounts are seen, that a permission is needed, or that the times are
        /// others. The pages have to be written anew for such a Sight, and must not be shown as they are.
        public init?(
            connections: ProviderCapabilities, processes: ProcessCapabilities, whileAPageIsOpen: Duration
        ) {
            let facts = connections.coverage
            guard facts.existence == .sampled, facts.startAndEnd == .sampled, facts.direction == .inferred,
                  facts.hostName == .unavailable, facts.bytes == .unavailable, connections.nameSources.isEmpty,
                  connections.scope == .sameUser, !connections.canEnforce, connections.needsFromPerson.isEmpty,
                  processes.sameUser.existence == .sampled, processes.sameUser.startAndExit == .sampled,
                  // "Every second", and most connections of one second are missed: at a look every T seconds, one that
                  // lives a second is missed with a chance of 1 - 1/T (sampling.md §4), which is over half past 2.
                  whileAPageIsOpen == .seconds(1), let interval = connections.interval, interval > .seconds(2)
            else { return nil }
            self.interval = interval
        }
    }

    /// Where a copy of Sight asks for updates.
    struct Updates: Sendable, Hashable {
        /// The server that is asked, from the app's Info.plist.
        public let host: String

        /// Whether Settings asks the person to move this release before it can check.
        public let mustMove: Bool

        /// `nil` when `host` is not a host's name: the Info.plist is a file that anyone can edit in a copy of theirs.
        public init?(host: String, mustMove: Bool) {
            guard UpdateText.isHostName(host) else { return nil }
            self.host = host
            self.mustMove = mustMove
        }
    }

    /// Where the meter's rows light another cell. The meter itself says so, in `SightPresentation`.
    struct Meter: Sendable, Hashable {
        /// The share of the CPU in use up to which the row has one cell.
        public let oneCellOfCPU: Double

        /// The same for two cells.
        public let twoCellsOfCPU: Double

        /// The same for three. Above it are four.
        public let threeCellsOfCPU: Double

        /// The share of memory in use from which the row has two cells.
        public let twoCellsOfMemory: Double

        /// The rate, in bytes per second, at or below which the network row has no cell.
        public let noCellOfNetwork: Double

        /// The least that the network row is measured against, in bytes per second.
        public let quietNetwork: Double

        /// The rate, in bytes per second, above which the network row has all its cells in an hour as quiet as that.
        public let allCellsOfQuietNetwork: Double

        /// Says where the rows change.
        public init(
            oneCellOfCPU: Double,
            twoCellsOfCPU: Double,
            threeCellsOfCPU: Double,
            twoCellsOfMemory: Double,
            noCellOfNetwork: Double,
            quietNetwork: Double,
            allCellsOfQuietNetwork: Double
        ) {
            self.oneCellOfCPU = oneCellOfCPU
            self.twoCellsOfCPU = twoCellsOfCPU
            self.threeCellsOfCPU = threeCellsOfCPU
            self.twoCellsOfMemory = twoCellsOfMemory
            self.noCellOfNetwork = noCellOfNetwork
            self.quietNetwork = quietNetwork
            self.allCellsOfQuietNetwork = allCellsOfQuietNetwork
        }
    }
}
