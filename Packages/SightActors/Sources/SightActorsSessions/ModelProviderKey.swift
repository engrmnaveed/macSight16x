// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Names a model provider by its key in the destination knowledge base, such as `example-model-service`. It comes from
/// the knowledge base, never from a connection.
public struct ModelProviderKey: TypedIdentifier {
    public let rawValue: String

    /// Wraps a knowledge base key.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}
