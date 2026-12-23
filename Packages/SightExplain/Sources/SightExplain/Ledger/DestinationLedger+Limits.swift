// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension DestinationLedger {
    /// How much a ledger lists and follows, so that its memory is bounded whatever the day's connections are. What is
    /// past a limit is counted, never dropped without a word.
    ///
    /// The numbers are starting values, to **verify** against recorded days.
    struct Limits: Sendable, Hashable {
        /// The most of the person's places on the network a day lists. The places past it are added up (`LedgerRest`).
        /// What is not kept is one place, always listed.
        public let places: Int

        /// The most of this Mac's ports a day lists, apart from `places`, so that a scan of the one takes no place from
        /// the other.
        public let thisMacPorts: Int

        /// The most of another account's places a day lists, apart from the person's.
        public let anotherAccountsPlaces: Int

        /// The most places of an account past those listed that are told apart, so that they can be counted. With more,
        /// the count is at least this.
        public let countedPlaces: Int

        /// The most users an entry lists.
        public let users: Int

        /// The most hosts an entry lists.
        public let hosts: Int

        /// The most addresses and ports a host lists, and the connections with no host.
        public let endpoints: Int

        /// The most gaps a day lists, and apart from them the most stretches seen only at looks.
        public let gaps: Int

        /// The most open connections a ledger follows.
        public let openConnections: Int

        /// Makes limits. One below zero is taken as zero, and at least one place past those listed is told apart:
        /// a count of them is never of none.
        public init(
            places: Int,
            thisMacPorts: Int,
            anotherAccountsPlaces: Int,
            countedPlaces: Int,
            users: Int,
            hosts: Int,
            endpoints: Int,
            gaps: Int,
            openConnections: Int
        ) {
            self.places = max(0, places)
            self.thisMacPorts = max(0, thisMacPorts)
            self.anotherAccountsPlaces = max(0, anotherAccountsPlaces)
            self.countedPlaces = max(1, countedPlaces)
            self.users = max(0, users)
            self.hosts = max(0, hosts)
            self.endpoints = max(0, endpoints)
            self.gaps = max(0, gaps)
            self.openConnections = max(0, openConnections)
        }

        /// The limits the product uses.
        ///
        /// The places are more than the busiest page the design draws lists (10,238, X5), and few enough that a day
        /// full of them is held in tens of megabytes and read in about a second or less (views.md §15.1). This Mac's
        /// ports and another account's places are fewer: more than anything but a scan reaches. The open connections
        /// are what the stream contract lets one stream hold open (architecture §16.2).
        public static let standard = Limits(
            places: 16384,
            thisMacPorts: 1024,
            anotherAccountsPlaces: 1024,
            countedPlaces: 65536,
            users: 32,
            hosts: 32,
            endpoints: 16,
            gaps: 1024,
            openConnections: ProviderStream.openRecordLimit
        )
    }
}
