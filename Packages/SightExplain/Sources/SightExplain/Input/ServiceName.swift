// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A service's name as the destination knowledge base gives it, once the knowledge base's reader validated it.
///
/// A recognized service is named by this, never by text a connection supplied. The one public way to make one,
/// `init(service:)`, takes an entry of the knowledge base (`DestinationService`), which only its reader makes, from a
/// file it read through every rule (destinations.md §6), as `SentenceName.init(agent:)` takes the registry's entry.
/// So no caller can pass text that no reader checked. A sentence makes its `SentenceName` from this, when it is built,
/// with `SentenceName.init(service:)`.
///
/// It is not `Codable`: decoding would make a name from any text.
public struct ServiceName: Sendable, Equatable {
    /// The name, which the reader validated. Untrusted until a `SentenceName` is made of it.
    let text: ObservedString

    /// The name of a service the knowledge base's reader read from its file.
    public init(service: DestinationService) {
        text = service.name
    }

    /// Wraps a name the knowledge base's reader validated. Internal, so that only this package's tests use it.
    init(validated text: ObservedString) {
        self.text = text
    }
}

extension ServiceName: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<service name>"
}
