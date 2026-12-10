// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A service's name as the destination knowledge base gives it, once the knowledge base's reader validated it.
///
/// A recognized service is named by this, never by text a connection supplied. There is no public way to make one yet,
/// because the reader does not exist (M2-09, a later pull request): it will add a public initializer that takes its
/// validated entry, as `SentenceName.init(agent:)` takes the registry's, so that no caller can pass text no reader
/// checked. Until then the type is made only inside the package. A sentence makes its `SentenceName` from this, when it
/// is built, with `SentenceName.init(service:)`.
///
/// It is not `Codable`: decoding would make a name from any text.
public struct ServiceName: Sendable, Equatable {
    /// The name, which the reader validated. Untrusted until a `SentenceName` is made of it.
    let text: ObservedString

    /// Wraps a name the knowledge base's reader validated.
    init(validated text: ObservedString) {
        self.text = text
    }
}

extension ServiceName: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<service name>"
}
