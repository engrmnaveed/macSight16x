// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One process's connection to a service the knowledge base puts among the model providers.
///
/// It says what the provider's name rests on, and has no case for a name the program only claimed, for a domain many
/// customers share or for this Mac: none of them shows that a model provider was reached (`../decisions.md` #50 a), so
/// none can be passed to the rule. This package may not read the knowledge base, so whoever makes a contact checks the
/// category and the evidence.
public struct ModelProviderContact: Sendable, Hashable {
    /// What shows that the connection went to the provider.
    public enum Basis: Sendable, Hashable, CaseIterable {
        /// The address itself.
        case address
        /// A host name tied to the address by something other than the program.
        case boundName
    }

    /// The process that made the connection.
    public let process: ProcessKey

    /// The provider.
    public let provider: ModelProviderKey

    /// What shows it.
    public let basis: Basis

    /// When the connection was first seen, on the stream's clock.
    public let firstSeen: Date

    /// When it was last seen, never before `firstSeen`. A connection held open is a contact all the way between.
    public let lastSeen: Date

    /// Makes a contact. A last sighting given before the first is taken as at the first.
    public init(process: ProcessKey, provider: ModelProviderKey, basis: Basis, firstSeen: Date, lastSeen: Date) {
        self.process = process
        self.provider = provider
        self.basis = basis
        self.firstSeen = firstSeen
        self.lastSeen = max(firstSeen, lastSeen)
    }
}
