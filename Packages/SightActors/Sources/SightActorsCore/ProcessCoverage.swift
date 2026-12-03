// SPDX-License-Identifier: Apache-2.0

import SightCore

/// How well a provider knows each kind of fact about a process.
///
/// One field per fact, so a provider cannot leave a fact out and no reader has to fall back on a default.
public struct ProcessCoverage: Sendable, Codable, Hashable {
    /// That a process ran at all.
    public var existence: Coverage

    /// Its start and its exit, as they happen.
    public var startAndExit: Coverage

    /// The process that started it.
    public var parent: Coverage

    /// The account it runs as.
    public var owner: Coverage

    /// The path and name of its program.
    public var executable: Coverage

    /// Who signed its program.
    public var signingIdentity: Coverage

    /// The folder it was working in.
    public var workingDirectory: Coverage

    /// The app the system holds responsible for it.
    public var responsibleProcess: Coverage

    /// Makes a table from the coverage of every fact.
    public init(
        existence: Coverage,
        startAndExit: Coverage,
        parent: Coverage,
        owner: Coverage,
        executable: Coverage,
        signingIdentity: Coverage,
        workingDirectory: Coverage,
        responsibleProcess: Coverage
    ) {
        self.existence = existence
        self.startAndExit = startAndExit
        self.parent = parent
        self.owner = owner
        self.executable = executable
        self.signingIdentity = signingIdentity
        self.workingDirectory = workingDirectory
        self.responsibleProcess = responsibleProcess
    }

    /// The coverage of one fact.
    public subscript(fact: ProcessFact) -> Coverage {
        switch fact {
        case .existence: existence
        case .startAndExit: startAndExit
        case .parent: parent
        case .owner: owner
        case .executable: executable
        case .signingIdentity: signingIdentity
        case .workingDirectory: workingDirectory
        case .responsibleProcess: responsibleProcess
        }
    }
}
