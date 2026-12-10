// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Gives the identifiers new projects get, so that the session engine reads no source of randomness itself.
public protocol ProjectIDSource: Sendable {
    /// A new identifier.
    mutating func next() -> ProjectID
}

/// Random identifiers, as the app gives them: never derived from a path (decision #60 d).
public struct RandomProjectIDs: ProjectIDSource {
    /// Makes the source.
    public init() {}

    /// A new random identifier.
    public mutating func next() -> ProjectID {
        ProjectID()
    }
}
