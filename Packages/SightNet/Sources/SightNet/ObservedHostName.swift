// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A host name as a provider saw it, with the source it came from. The name is untrusted text.
public struct ObservedHostName: Sendable, Codable, Hashable {
    /// The name. Untrusted.
    public var name: ObservedString

    /// Where the provider got the name.
    public var source: NameSource

    /// Makes a host name from observed text and its source.
    public init(name: ObservedString, source: NameSource) {
        self.name = name
        self.source = source
    }
}
