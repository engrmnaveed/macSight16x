// SPDX-License-Identifier: Apache-2.0

/// The limits the probe holds itself to. Each is stated in its output.
public enum Limits {
    /// The most characters (Unicode code points) of a path that are shown. A longer one is cut and marked.
    public static let pathCharacters = 1024
    /// The most characters of a signing or team identifier that are shown.
    public static let identifierCharacters = 256
    /// The most processes in one report.
    public static let processes = 256
    /// The most process ids that can be named in one run.
    public static let pointedAtProcesses = 32
    /// The most parent links followed above one process.
    public static let linksAbove = 32
}
