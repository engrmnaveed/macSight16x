// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The copy of a data file bundled with the app, and the SHA-256 digest of it that the build compiled into the app.
///
/// A file among the app's resources is not checked when the app runs the way its executable is, so the compiled
/// digest is what vouches for it. The app reads the bytes; nothing here reads a file.
///
/// Only the chooser makes one, from the bytes it is given and the entry of `CompiledDigests` for them. Nothing outside
/// this module can pair bytes with a digest of its own choosing, because that would vouch for them.
public struct BundledDataFile: Sendable {
    /// The file's bytes, as the app read them from its resources.
    public let bytes: [UInt8]

    /// The digest compiled into the app for this file.
    public let digest: RegistryDigest

    /// A bundled copy and its compiled digest. Inside this module only, so that nothing outside can vouch for bytes
    /// with a digest it computed from them.
    init(bytes: [UInt8], digest: RegistryDigest) {
        self.bytes = bytes
        self.digest = digest
    }
}
