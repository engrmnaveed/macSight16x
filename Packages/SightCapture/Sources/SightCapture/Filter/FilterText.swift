// SPDX-License-Identifier: Apache-2.0

/// A text value, held as Unicode scalars so that two values are equal only when their scalars are: never through
/// `String` equality, which treats canonically equivalent text as the same (é as one scalar and as two, the Kelvin
/// sign and `K`). It may hold text that was observed; printing it gives a placeholder.
public enum FilterText: Sendable, Hashable {
    /// Text written in quotes. It matches exactly these scalars, capitals included.
    case exact([Unicode.Scalar])
    /// Text written bare, with no `*`. It matches these scalars with ASCII capitals folded, and nothing else folded.
    case folded([Unicode.Scalar])
    /// Text written bare with one or more `*`: the text between the stars, in order, the first and last possibly
    /// empty. Each `*` stands for any run of characters; the text between matches with ASCII capitals folded.
    case pattern([[Unicode.Scalar]])
}

extension FilterText: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The text is never printed.
    public var description: String {
        "<filter text>"
    }

    /// A fixed placeholder. The text is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a filter does not print its text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
