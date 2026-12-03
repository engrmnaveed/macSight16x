// SPDX-License-Identifier: Apache-2.0

/// One kind of thing a provider can know about a process.
public enum ProcessFact: String, Sendable, Codable, Hashable, CaseIterable {
    /// That the process ran at all.
    case existence
    /// Its start and its exit, as they happen.
    case startAndExit
    /// The process that started it.
    case parent
    /// The account it runs as.
    case owner
    /// The path and name of its program.
    case executable
    /// Who signed its program.
    case signingIdentity
    /// The folder it was working in.
    case workingDirectory
    /// The app the system holds responsible for it.
    case responsibleProcess
}
