// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Names an agent: one in the registry, such as `example-agent`, or one the person told Sight about. It comes from the
/// registry or is made from the signature the person's answer is kept by, never from what a process says of itself.
public struct AgentKey: TypedIdentifier {
    /// How the key of an agent the person told Sight about starts. No registry file may list such a key.
    public static let toldPrefix = "told-"

    public let rawValue: String

    /// Wraps a registry key as an agent key.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

extension AgentKey {
    /// Whether two keys have the same UTF-8 bytes. Swift's `==` on text would call canonically equivalent keys
    /// equal. Native text keeps its bytes in one buffer, which is compared directly; other text is compared byte
    /// by byte as it is read.
    func hasSameBytes(as other: AgentKey) -> Bool {
        let direct = rawValue.utf8.withContiguousStorageIfAvailable { mine in
            other.rawValue.utf8.withContiguousStorageIfAvailable { theirs in
                mine.count == theirs.count && mine.elementsEqual(theirs)
            }
        }
        if case let .some(.some(same)) = direct {
            return same
        }
        return rawValue.utf8.elementsEqual(other.rawValue.utf8)
    }
}
