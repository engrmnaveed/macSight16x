// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// What the sampling provider's pass is set up with: whose processes are the person's, the tables its records are
/// held to, the open-record limit and where connection identifiers start.
public struct SamplingConfiguration: Sendable, Equatable {
    /// The account the person's processes run as. Connections are read for these only (`ProcessScope.sameUser`).
    public var personUserID: UInt32

    /// The connection provider's table. Records are held to it, and the capabilities report it with the interval and
    /// the counts of the latest look.
    public var connectionCapabilities: ProviderCapabilities

    /// The process provider's table, used the same way.
    public var processCapabilities: ProcessCapabilities

    /// The most open records each stream reports: `mostOpenRecords`, or fewer in tests.
    public var openRecordLimit: Int

    /// The most open records the sampler reports on each stream: one fewer than `ProviderStream.openRecordLimit`, so
    /// that a resync fits one subscriber's buffer of `ProviderStream.bufferLimit` events: its gap, every open record,
    /// its marker, and the latest look for connections, or that the first pass is over for processes.
    public static let mostOpenRecords = ProviderStream.openRecordLimit - 1

    /// Where connection identifiers start: a random value when a provider starts, a fixed one in tests.
    public var connectionIDBase: UUID

    /// Makes a configuration. A limit outside 1 to `mostOpenRecords` is brought inside it.
    public init(
        personUserID: UInt32,
        connectionIDBase: UUID,
        openRecordLimit: Int = mostOpenRecords,
        connectionCapabilities: ProviderCapabilities = .sampling,
        processCapabilities: ProcessCapabilities = .sampling
    ) {
        self.personUserID = personUserID
        self.connectionIDBase = connectionIDBase
        self.openRecordLimit = min(max(1, openRecordLimit), Self.mostOpenRecords)
        self.connectionCapabilities = connectionCapabilities
        self.processCapabilities = processCapabilities
    }
}
