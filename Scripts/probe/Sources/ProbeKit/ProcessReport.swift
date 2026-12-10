// SPDX-License-Identifier: Apache-2.0

/// One process as it will be shown: home folder replaced, text cut, nothing escaped yet.
public struct ProcessReport: Sendable, Equatable {
    /// Its place in the report, counting from 1.
    public let index: Int
    /// The index of its parent, or `nil` when the parent is not in the report.
    public let parentIndex: Int?
    /// Why it is in the report.
    public let role: ProcessRole
    /// The executable path with the home folder shown as `~`, cut to `Limits.pathCharacters`.
    public let path: Observation<Shown>
    /// The code signature facts.
    public let signing: Observation<SigningReport>
    /// Whether the file name is a known shell or interpreter, or `nil` when the path was not read.
    public let isShellOrInterpreter: Bool?
    /// Set when the system would not say which processes are below this one.
    public let descendantsNotRead: ReadFailure?

    init(_ process: ListedProcess, home: HomeFolder) {
        index = process.index
        parentIndex = process.parentIndex
        role = process.role
        switch process.path {
        case let .read(path):
            self.path = .read(Shown(home.shortened(path), limit: Limits.pathCharacters))
            isShellOrInterpreter = KnownShells.isShellOrInterpreter(path: path)
        case let .notRead(failure):
            path = .notRead(failure)
            isShellOrInterpreter = nil
        }
        switch process.signing {
        case let .read(facts): signing = .read(SigningReport(facts))
        case let .notRead(failure): signing = .notRead(failure)
        }
        descendantsNotRead = process.descendantsNotRead
    }
}
