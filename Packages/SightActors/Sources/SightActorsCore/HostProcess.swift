// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A process above a session's root that hosts it, as the table showed it when the host was found.
public struct HostProcess: Sendable, Codable, Hashable {
    /// The process.
    public var process: ProcessKey

    /// The path of its program. Untrusted.
    public var executablePath: Observed<ObservedString>

    /// Who signed its program. The way to name a known app is by this signature, never by its path.
    public var signing: Observed<SigningIdentity>

    /// Makes a host process from what the table showed.
    public init(process: ProcessKey, executablePath: Observed<ObservedString>, signing: Observed<SigningIdentity>) {
        self.process = process
        self.executablePath = executablePath
        self.signing = signing
    }
}

extension HostProcess {
    /// What the host walk keeps of a record.
    init(of record: ObservedProcess) {
        self.init(process: record.key, executablePath: record.executablePath, signing: record.signing)
    }
}
