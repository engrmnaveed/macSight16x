// SPDX-License-Identifier: Apache-2.0

/// The one parent folder a label adds when two projects' names collide.
///
/// A parent that is a home folder is not given by its name, which would be an account's name: it is a case of its own,
/// so that a screen says its own word for it. The name of any other parent is display text, untrusted in meaning, and
/// printing a parent never gives it.
public enum ProjectParent: Sendable, Hashable {
    /// A folder of this name, as the display function for observed names shows it.
    case named(String)

    /// A home folder: the person's own, or any account's. Its name is not carried.
    case homeFolder
}

extension ProjectParent: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. A name is never printed.
    public var description: String {
        "<parent folder>"
    }

    /// A fixed placeholder. A name is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a parent does not print a name.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
