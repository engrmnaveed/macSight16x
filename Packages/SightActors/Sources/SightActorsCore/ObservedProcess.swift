// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One process as a provider saw it: the inputs to deciding who is behind it.
///
/// A fact the provider may not have is `Observed`: known, or unknown with a reason. Nothing here is a guess
/// or a default, so the initializer asks for every field. Arguments and environment values are not part of
/// the record.
public struct ObservedProcess: Sendable, Codable, Equatable {
    /// Identifies the process: its pid and the moment it started.
    public var key: ProcessKey

    /// The provider that reported it. Read the other fields against that provider's capabilities.
    public var source: ProcessProviderID

    /// Its parent when the provider first saw it. A process first seen late may already have been handed
    /// to `launchd`.
    public var parent: Observed<ProcessKey>

    /// The numeric identifier of the account it runs as.
    public var ownerUserID: Observed<UInt32>

    /// The path of its program. Untrusted.
    public var executablePath: Observed<ObservedString>

    /// Its short name, as the system lists it. Untrusted.
    public var name: Observed<ObservedString>

    /// Who signed its program.
    public var signing: Observed<SigningIdentity>

    /// The folder it was working in when the provider looked. Untrusted.
    public var workingDirectory: Observed<ObservedString>

    /// The app the system holds responsible for it.
    public var responsible: Observed<ProcessKey>

    /// When the provider first saw it. The moment it started is in `key`.
    public var firstSeen: Date

    /// When the provider last saw it running.
    public var lastSeen: Date

    /// How the provider learned it was gone, or `nil` while it is running as far as the provider knows.
    public var exit: ProcessExit?

    /// Makes a record from everything the provider knows and does not know.
    public init(
        key: ProcessKey,
        source: ProcessProviderID,
        parent: Observed<ProcessKey>,
        ownerUserID: Observed<UInt32>,
        executablePath: Observed<ObservedString>,
        name: Observed<ObservedString>,
        signing: Observed<SigningIdentity>,
        workingDirectory: Observed<ObservedString>,
        responsible: Observed<ProcessKey>,
        firstSeen: Date,
        lastSeen: Date,
        exit: ProcessExit?
    ) {
        self.key = key
        self.source = source
        self.parent = parent
        self.ownerUserID = ownerUserID
        self.executablePath = executablePath
        self.name = name
        self.signing = signing
        self.workingDirectory = workingDirectory
        self.responsible = responsible
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
        self.exit = exit
    }
}
