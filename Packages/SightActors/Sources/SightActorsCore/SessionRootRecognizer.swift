// SPDX-License-Identifier: Apache-2.0

/// Says whether a process runs a known agent, and so may start that agent's session.
///
/// The registry's matcher (M2-05) is the real one. A recognizer is a pure function of the record: no I/O, no
/// clock, no logging of observed text, and the same record always gets the same answer. It reads the program's
/// path and signature and nothing else, since those are all a table keeps of a program the process left
/// (`LeftProgram`). The resolver checks that the record has what the claimed rule needs and refuses a match that
/// does not.
public protocol SessionRootRecognizer: Sendable {
    /// The agent this process runs, or `nil` if it runs none the recognizer knows.
    func sessionRoot(_ process: ObservedProcess) -> AgentMatch?
}
