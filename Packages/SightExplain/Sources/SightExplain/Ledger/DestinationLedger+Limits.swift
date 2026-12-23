// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension DestinationLedger {
    /// How much a ledger lists and follows, so that its memory is bounded by the places the day reached and not by its
    /// connections. What is past a limit is counted, never dropped without a word.
    ///
    /// The numbers are starting values, to **verify** against recorded days. There is no limit on the places: a view of
    /// a live day reads them from the store's roll-up, a page at a time.
    struct Limits: Sendable, Hashable {
        /// The most users an entry lists.
        public let users: Int

        /// The most hosts an entry lists.
        public let hosts: Int

        /// The most addresses and ports a host lists, and the connections with no host.
        public let endpoints: Int

        /// The most gaps a day lists.
        public let gaps: Int

        /// The most open connections a ledger follows.
        public let openConnections: Int

        /// Makes limits. One below zero is taken as zero.
        public init(users: Int, hosts: Int, endpoints: Int, gaps: Int, openConnections: Int) {
            self.users = max(0, users)
            self.hosts = max(0, hosts)
            self.endpoints = max(0, endpoints)
            self.gaps = max(0, gaps)
            self.openConnections = max(0, openConnections)
        }

        /// The limits the product uses. The open connections are what the stream contract lets one stream hold open
        /// (architecture §16.2).
        public static let standard = Limits(
            users: 32,
            hosts: 32,
            endpoints: 16,
            gaps: 1024,
            openConnections: ProviderStream.openRecordLimit
        )
    }
}
