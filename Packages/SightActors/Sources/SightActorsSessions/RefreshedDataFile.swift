// SPDX-License-Identifier: Apache-2.0

/// A copy of a data file refreshed after the app was built, and its detached signature. Both are untrusted until the
/// signature verifies. The app fetches and reads them (M6); nothing here reads a file or the network.
public struct RefreshedDataFile: Sendable {
    /// The file's bytes, exactly as they arrived.
    public let bytes: [UInt8]

    /// The detached signature that came with it: 64 bytes, if it is one.
    public let signature: [UInt8]

    /// A refreshed copy and its signature.
    public init(bytes: [UInt8], signature: [UInt8]) {
        self.bytes = bytes
        self.signature = signature
    }
}
