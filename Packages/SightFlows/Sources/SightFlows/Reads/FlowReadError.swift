// SPDX-License-Identifier: Apache-2.0

/// Why a read of the stored connections gave nothing.
public enum FlowReadError: Error, Sendable, Hashable {
    /// The store has been closed.
    case unavailable
    /// The database could not be read.
    case readFailed
    /// Nothing that says where anything connected is given for now, since some of what is stored must still be cleared.
    /// Ask again later: the store goes on with it by itself.
    case clearing(FlowClearing)
}
