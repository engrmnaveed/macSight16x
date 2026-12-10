// SPDX-License-Identifier: Apache-2.0

/// Everything the probe reads about the system, and nothing more. Tests give it invented records.
///
/// There is no way to ask for a process's arguments, environment or working directory: the probe has
/// no such question to ask.
public protocol ProcessSource: Sendable {
    /// The person's home folder as the system names it, and its resolved form when that differs.
    var homeFolders: [String] { get }
    /// The id of the process's parent.
    func parentID(of pid: Int32) -> Observation<Int32>
    /// The ids of the processes whose parent this is, in no particular order.
    func childIDs(of pid: Int32) -> Observation<[Int32]>
    /// The path of the process's executable. Untrusted text.
    func executablePath(of pid: Int32) -> Observation<String>
    /// What the running process's code signature says.
    func signing(of pid: Int32) -> Observation<SigningFacts>
}
