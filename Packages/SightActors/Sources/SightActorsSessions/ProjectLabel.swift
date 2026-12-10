// SPDX-License-Identifier: Apache-2.0

/// What a person sees of a project: the folder's name, and one parent folder only when two projects' names collide.
///
/// Both are display text that went through the display function for observed names, and are untrusted in meaning: a
/// folder can be named anything. Neither is a path, and the full path is never shown by default. A parent that is a
/// home folder is a case of its own, never the account's name. Printing a label gives a fixed placeholder.
public struct ProjectLabel: Sendable, Hashable {
    /// The folder's name, or `nil` if nothing readable is left of it. The words for that are the screen's.
    public let name: String?

    /// The folder that holds it, or `nil` if there is none to show: the names did not collide, the folder is directly
    /// under `/`, or nothing readable is left of the parent's name.
    public let parent: ProjectParent?

    /// Makes a label.
    public init(name: String?, parent: ProjectParent?) {
        self.name = name
        self.parent = parent
    }
}

extension ProjectLabel: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The text is never printed.
    public var description: String {
        "<project label>"
    }

    /// A fixed placeholder. The text is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a label does not print the text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
