// SPDX-License-Identifier: Apache-2.0

/// The command line of the probe, apart from the process it runs in: it takes the arguments and a source
/// of facts, and hands back what to print and the exit status.
public enum Command {
    /// The report was printed, and every process named was found.
    public static let succeeded: Int32 = 0
    /// The report was printed, but at least one process named could not be found.
    public static let someNotFound: Int32 = 1
    /// The command line could not be used. Nothing was read.
    public static let badUsage: Int32 = 2

    /// The text printed for `--help` and after a usage error.
    public static let usage = """
    Usage: probe [--ancestors] [--json] PID [PID ...]

    Reads facts about the processes you point it at, and everything below them, that a registry rule
    for an agent matches on: the executable path (your home folder shown as ~), the signing identifier,
    the team identifier, whether it is a platform binary, whether it is ad hoc signed, how its code
    checks against "\(AppleAnchorCheck.requirementText)", and whether its file name is a known shell
    or interpreter.

      --ancestors   also report the chain above each process, up to launchd
      --json        print one JSON document instead of text
      -h, --help    print this text

    It never reads a process's arguments, environment or working directory, and it never lists the
    other processes on the Mac. A process id of 0 or 1 is refused. Up to \(Limits.pointedAtProcesses) ids,
    and up to \(Limits.processes) processes in a report.
    Exit status: 0 done, 1 a process you named was not found, 2 the command line could not be used.
    """

    /// Runs the command. `arguments` are those after the program's name. The report goes to `output`;
    /// anything the person needs to hear about a problem goes to `errors`.
    public static func run(
        arguments: [String],
        source: any ProcessSource,
        output: (String) -> Void,
        errors: (String) -> Void
    ) -> Int32 {
        switch Options.parse(arguments) {
        case .help:
            output(usage + "\n")
            return succeeded
        case let .invalid(message):
            errors("probe: \(message)\n\n\(usage)\n")
            return badUsage
        case let .run(options):
            return report(options, source: source, output: output, errors: errors)
        }
    }

    private static func report(
        _ options: Options,
        source: any ProcessSource,
        output: (String) -> Void,
        errors: (String) -> Void
    ) -> Int32 {
        let lister = ProcessLister(source: source, includesAncestors: options.includesAncestors)
        let listing = lister.list(pointedAt: options.pointedAt)
        let report = Report(
            listing,
            home: HomeFolder(source.homeFolders),
            includesAncestors: options.includesAncestors
        )
        output(options.json ? JSONRenderer.render(report) : PlainRenderer.render(report))
        guard listing.pointedAtNotFound > 0 else {
            return succeeded
        }
        errors("probe: \(listing.pointedAtNotFound) of the processes you named could not be found\n")
        return someNotFound
    }
}
