// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The program a process runs, read from its own path: never who is behind it.
///
/// The resolver answers who is behind a process, so for a program in no session that was started in a terminal it
/// names the terminal (`LineageResolver`). What may be an agent is the program itself, wherever it runs, so the rule
/// for possible agents asks this instead (actors-and-agents §5).
public enum OwnProgram {
    /// The program a process runs, as an actor: the app whose bundle holds it, else the program, else not known.
    ///
    /// Never a session and never macOS. A bundle's path is a location, not an identity (`AttributedActor.app`). A
    /// shell, an interpreter or a launcher is named by its own path, also in an app's bundle: anyone can run a script
    /// with the interpreter an app ships, and that is not the app.
    public static func actor(of record: ObservedProcess) -> AttributedActor {
        if !isRunner(record), let bundle = AppBundle.enclosing(record.executablePath) {
            return .app(bundlePath: bundle)
        }
        switch record.executablePath {
        case let .known(path): return .program(path: path)
        case let .unknown(reason): return .notKnown(reason)
        }
    }

    /// Whether a program at a path is in an app's bundle. The resolver then names that app for it and never the path
    /// (`LineageResolver`). It says where the program is, and not that it is the app's.
    public static func isInApp(programAt path: ObservedString) -> Bool {
        bundle(ofProgramAt: path) != nil
    }

    /// The bundle the resolver finds for the program itself. Its location can tell it from an app further up the
    /// chain. Only the program's own signature can identify it.
    public static func bundle(ofProgramAt path: ObservedString) -> ObservedString? {
        AppBundle.enclosing(.known(path))
    }

    /// Whether two processes run programs of one app: both in one bundle, and neither a shell, an interpreter or a
    /// launcher, which runs whatever it is given and so is never the app, whoever started it.
    public static func isSameApp(_ record: ObservedProcess, as other: ObservedProcess) -> Bool {
        !isRunner(record) && !isRunner(other) && isInSameBundle(record, as: other)
    }

    /// Whether the programs two processes run are in one app's bundle, its path compared byte for byte.
    public static func isInSameBundle(_ record: ObservedProcess, as other: ObservedProcess) -> Bool {
        guard let bundle = AppBundle.enclosing(record.executablePath),
              let otherBundle = AppBundle.enclosing(other.executablePath)
        else { return false }
        return bundle.untrusted.utf8.elementsEqual(otherBundle.untrusted.utf8)
    }

    /// The highest process that runs the same program as this one, or `nil` if the table does not hold this one.
    ///
    /// Only an app's processes are one program (`isSameApp(_:as:)`), so a helper leads to its app, also through a shell
    /// or another app between them. A program with no bundle stands alone. So does a shell, an interpreter or a
    /// launcher, also one in an app's bundle: the same one above it may run something else. The walk follows the
    /// resolver's rules, as `HostApp.find(above:in:)` does.
    public static func topProcess(of key: ProcessKey, in table: some ProcessTable) -> ObservedProcess? {
        guard let record = table.record(key) else { return nil }
        var top = record
        var current = record
        var links = 0
        while links < Walk.linkLimit,
              case let .parent(parent) = Walk.parentLink(of: current, in: table),
              let above = table.record(parent)
        {
            links += 1
            current = above
            if isSameApp(above, as: record) {
                top = above
            }
        }
        return top
    }

    /// Whether a process runs a program that runs whatever it is given.
    private static func isRunner(_ record: ObservedProcess) -> Bool {
        ScriptRunner(of: record) != nil
    }
}
