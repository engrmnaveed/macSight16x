// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// A data file the app uses only once its bytes are vouched for, the bundled copy by the digest compiled into the app
/// and a refreshed copy by a signature, and only once a strict reader has read it whole (architecture §11).
public protocol SignedDataFile: Sendable {
    /// Why the reader refuses a file: a fixed list that carries nothing from the file.
    associatedtype Refusal: Error, Hashable, CaseIterable, PubliclyLoggable

    /// The kind of file, which its signature covers.
    static var kind: DataFileKind { get }

    /// The largest file, in bytes. A larger one is refused before its digest or signature is checked.
    static var byteLimit: Int { get }

    /// Reads a file's bytes whole, or refuses them with the first rule they break.
    static func read(_ bytes: [UInt8]) throws(Refusal) -> Self

    /// The file's sequence: at least 1, raised with every signed release, and the only field that orders files.
    var sequence: Int { get }
}

/// The agent registry is a signed data file of kind `agents`, read by its strict reader (actors-and-agents §3).
extension AgentRegistry: SignedDataFile {
    /// The agent registry's kind.
    public static var kind: DataFileKind {
        .agents
    }

    /// The registry's size limit, `RegistryLimits.fileBytes`.
    public static var byteLimit: Int {
        RegistryLimits.fileBytes
    }

    /// Reads a registry file whole, or refuses it.
    public static func read(_ bytes: [UInt8]) throws(RegistryRefusal) -> AgentRegistry {
        try AgentRegistry(decoding: bytes)
    }
}

/// Sight's own list of browsers is a signed data file of kind `browsers`, read by its strict reader.
extension BrowserCatalog: SignedDataFile {
    /// The list's kind.
    public static var kind: DataFileKind {
        .browsers
    }

    /// The registry's size limit, `RegistryLimits.fileBytes`, which the list shares.
    public static var byteLimit: Int {
        RegistryLimits.fileBytes
    }

    /// Reads a list whole, or refuses it.
    public static func read(_ bytes: [UInt8]) throws(RegistryRefusal) -> BrowserCatalog {
        try BrowserCatalog(decoding: bytes)
    }
}
