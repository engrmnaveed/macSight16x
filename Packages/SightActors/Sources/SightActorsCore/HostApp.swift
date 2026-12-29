// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a session was started from, as far as the processes above its root show (actors-and-agents.md §2).
///
/// It is worked out once, at the root's first sight, and shown for orientation only: it is never an identity and
/// never decides a scope.
public enum HostApp: Sendable, Codable, Hashable {
    /// The nearest process above the root whose program is inside an app bundle: a terminal, an editor, or an
    /// app that runs agents. The bundle path is a location, not an identity, and is untrusted.
    case app(HostProcess, bundlePath: ObservedString)

    /// The root's own parent is `launchd`, as a launch agent's is. A process handed to `launchd` before it was
    /// first seen looks the same.
    case launchd

    /// No app above the root, up to `launchd`: the outermost process below `launchd`, such as a terminal
    /// multiplexer's server.
    case program(HostProcess)

    /// The walk stopped before it found an app or reached `launchd`, and why. An app may sit above where it
    /// stopped.
    case notKnown(WalkEnd)

    /// The app's name, when the host is an app: its bundle folder's name without the extension, as observed.
    /// Untrusted text, which may hold anything a folder name can: it can be `.` or `..` (from folders named
    /// `..app` and `...app`), or hold control characters, newlines and direction marks. It is never an identity
    /// and never used to build a path; show it only through the display function for observed names. No file is
    /// opened for it. `nil` when the host is not an app.
    public var appName: ObservedString? {
        guard case let .app(_, bundlePath) = self else { return nil }
        return AppBundle.name(of: bundlePath)
    }

    /// The process that hosts the session, or `nil` when it is `launchd` or not known.
    public var process: ProcessKey? {
        switch self {
        case let .app(host, _), let .program(host): host.process
        case .launchd, .notKnown: nil
        }
    }
}

public extension HostApp {
    /// Finds what hosts the session whose root is `root`, walking up from its parent.
    ///
    /// The walk follows the resolver's rules: records found by their full key, a parent that started strictly
    /// before its child, `launchd` known by pid 1, and at most `LineageResolver.depthLimit` links. It reads the
    /// table alone: no memory, no recognizer, no file.
    static func find(above root: ProcessKey, in table: some ProcessTable) -> HostApp {
        guard var current = table.record(root) else { return .notKnown(.notInTable) }
        var links = 0
        while true {
            switch Walk.parentLink(of: current, in: table) {
            case let .end(end):
                guard end == .launchd else { return .notKnown(end) }
                return links == 0 ? .launchd : .program(HostProcess(of: current))
            case let .parent(key):
                guard links < Walk.linkLimit else { return .notKnown(.depthLimit) }
                guard let parent = table.record(key) else { return .notKnown(.parentGone) }
                links += 1
                if let bundle = AppBundle.enclosing(parent.executablePath) {
                    return .app(HostProcess(of: parent), bundlePath: bundle)
                }
                current = parent
            }
        }
    }
}
