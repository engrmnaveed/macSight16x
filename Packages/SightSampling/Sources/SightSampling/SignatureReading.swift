// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Who signed a process's program, with the path of the program it was read for.
///
/// A signature belongs to one program. A process that replaces its program keeps its key, so a signature read before
/// the replacement says nothing about the program after it: the pass uses a signature only while the process's path
/// is the path it was read for, and otherwise reports the signature as not known.
public struct SignatureReading: Sendable, Hashable {
    /// The signature and how far it was checked.
    public var identity: SigningIdentity

    /// The path of the program the signature was read for. Untrusted, and used only for exact comparison.
    public var path: ObservedString

    /// Makes a reading of one program's signature.
    public init(identity: SigningIdentity, path: ObservedString) {
        self.identity = identity
        self.path = path
    }

    /// The signature, if it was read for the program at `path`; `nil` for any other path, or a path not known.
    func identity(forPath path: Observed<ObservedString>) -> SigningIdentity? {
        guard case let .known(current) = path else { return nil }
        return current == self.path ? identity : nil
    }
}
