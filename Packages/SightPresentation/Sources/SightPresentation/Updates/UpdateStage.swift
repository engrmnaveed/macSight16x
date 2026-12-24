// SPDX-License-Identifier: Apache-2.0

/// How far an update is that the person agreed to.
public enum UpdateStage: Sendable, Hashable {
    /// It is being fetched: the bytes that are here, and the whole size where the server said it.
    case downloading(received: Int64, expected: Int64?)
    /// It is here, and is being checked and unpacked.
    case unpacking
    /// Sight is about to close, to be replaced and opened again.
    case installing
}
