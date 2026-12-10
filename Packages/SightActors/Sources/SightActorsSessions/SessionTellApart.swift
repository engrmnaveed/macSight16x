// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// What tells one session of an agent from another on screen, and the order they are shown in.
///
/// Concurrent sessions of one agent are separate sessions, each keyed on its `SessionRoot`: two roots that differ only
/// in the kind of rule, or in the process, are two sessions. They are shown apart by project, then by start time, then
/// by host, and the order is total, so a list of them never shuffles. A per-project scope covers every session of that
/// project, and a session grant covers one.
///
/// Sessions with a project come first, by its name without regard to letter case and then by its parent. One whose
/// project has no readable name, or that has no project, comes after those that do. The start is the root process's, as
/// its key has it. Printing one gives no name and no path.
public struct SessionTellApart: Sendable, Hashable, Comparable {
    /// The session.
    public let root: SessionRoot

    /// The project's label, or `nil` if the session has no project or its project is not known.
    public let project: ProjectLabel?

    /// The host the session was started from.
    public let host: HostApp

    /// Makes what tells a session apart.
    public init(root: SessionRoot, project: ProjectLabel?, host: HostApp) {
        self.root = root
        self.project = project
        self.host = host
    }

    /// Whether this session is shown before the other.
    public static func < (lhs: SessionTellApart, rhs: SessionTellApart) -> Bool {
        lhs.order.lexicographicallyPrecedes(rhs.order)
    }

    /// What decides the order, most important first: the project, the start, the host, and then everything that makes
    /// up the root, so that two different sessions are never in no order. The agent's key is ordered by its bytes, as a
    /// session root compares it: text order would put two keys that only read alike in no order.
    private var order: [OrderPart] {
        let parentName: String? = if case let .named(name) = project?.parent {
            name
        } else {
            nil
        }
        return [
            .flag(project == nil),
            .flag(project?.name == nil),
            .text(project?.name?.lowercased() ?? ""),
            .flag(project?.parent != nil),
            .flag(parentName != nil),
            .text(parentName?.lowercased() ?? ""),
            .number(root.process.startMicroseconds),
            .flag(host.displayName == nil),
            .text(host.displayName?.lowercased() ?? ""),
            .number(Int64(root.process.pid)),
            .bytes(Array(root.agent.rawValue.utf8)),
            .text(root.rule.rawValue),
        ]
    }
}

/// One thing the order of sessions looks at. A flag that is set puts what it marks after what it does not. Two orders
/// are made of the same kinds of part in the same places, so a part is only ever compared with one of its own kind.
private enum OrderPart: Comparable {
    case flag(Bool)
    case text(String)
    case bytes([UInt8])
    case number(Int64)

    static func < (lhs: OrderPart, rhs: OrderPart) -> Bool {
        switch (lhs, rhs) {
        case let (.flag(first), .flag(second)): !first && second
        case let (.text(first), .text(second)): first < second
        case let (.bytes(first), .bytes(second)): first.lexicographicallyPrecedes(second)
        case let (.number(first), .number(second)): first < second
        default: false
        }
    }
}

extension SessionTellApart: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. A name or a path is never printed.
    public var description: String {
        "<session>"
    }

    /// A fixed placeholder. A name or a path is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping the value does not print a name or a path.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
