// SPDX-License-Identifier: Apache-2.0

/// The lab tool's scenarios: the one list. Each is run by its name from Terminal, one at a time, where the runbook in
/// the spike's README says. Every scenario touches only the lab tool's own children and its own fixed files.
enum LabScenario: String, CaseIterable, Sendable {
    /// Nothing but a start and an end, run from the test account's home folder, so that the client learns the folder
    /// from the lab tool's working folder.
    case home

    /// Starts `/usr/bin/true` by fork then exec, `LabPlan.forkedPrograms` times, one after the other.
    case forkThenExec
    /// The same by the system's spawn call, `LabPlan.spawnedPrograms` times.
    case posixSpawn

    /// The four fixed trees of `Shared/Lab.swift`.
    case burst, chain, doubleFork, openHelper
    /// What `openHelper` asks the system to start: lives `LabPlan.helperMilliseconds` and ends. Not run by hand.
    case helper

    /// Makes the decoy files.
    case makeDecoys
    /// Opens each decoy `LabPlan.opensPerDecoy` times for reading, and as often for writing (it writes nothing).
    case openDecoys
    /// Opens the first decoy `LabPlan.timedOpens` times for reading, and says how long that took.
    case timeDecoys
    /// Removes the decoy files and their folder.
    case removeDecoys

    /// Makes the file of fixed text in Documents.
    case makeDocument
    /// Reads it at once, as a direct child of the shell.
    case readDocument
    /// Reads it once the process that started the lab tool is gone, as a detached child.
    case readDocumentDetached
    /// Removes it.
    case removeDocument
}

/// The scenarios' fixed sizes. The three counts of children differ, so that the client's largest family of lab
/// children, read after each scenario, says by itself whether the children of that one were reported as forks.
enum LabPlan {
    static let forkedPrograms = 10
    static let spawnedPrograms = 20
    static let burstChildren = 40
    static let burstMilliseconds = 20
    static let chainDepth = 40
    static let chainMilliseconds = 20
    static let doubleForkMilliseconds = 200
    static let helperMilliseconds = 500
    static let opensPerDecoy = 10
    static let timedOpens = 20000
    /// How long a detached read waits for the process that started it to be gone.
    static let detachMilliseconds = 5000
    /// The longest a scenario may take: past it the system ends the lab tool, which asked for that itself.
    static let longestSeconds: UInt32 = 60
}
