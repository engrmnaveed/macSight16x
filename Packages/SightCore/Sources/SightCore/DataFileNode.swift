// SPDX-License-Identifier: Apache-2.0

/// One JSON value as the strict reader for data files read it: strings with their escapes read, numbers as their
/// exact text.
///
/// Its text is the file's, and untrusted. The reader of a kind of file checks each string against a rule, or puts it
/// in an `ObservedString`, before it goes anywhere else. Printing or interpolating a value gives a fixed placeholder,
/// never the text. A value is never deeper than the `DataFileLimits.depth` it was read with, which is never more than
/// `DataFileLimits.maximumDepth`.
public enum DataFileNode: Sendable, Equatable {
    /// An object's members, in the order the file gives them. No two have the same key, compared byte for byte.
    case object([DataFileMember])
    /// An array's elements, in order.
    case array([DataFileNode])
    /// A string, its escapes read. Untrusted.
    case string(String)
    /// A number, exactly as written. Untrusted.
    case number(String)
    /// `true` or `false`.
    case bool(Bool)
    /// `null`.
    case null
}

/// One member of a JSON object, as the strict reader for data files read it.
public struct DataFileMember: Sendable, Equatable {
    /// Its key, its escapes read. Untrusted.
    public var key: String
    /// Its value.
    public var value: DataFileNode

    /// A member with this key and value.
    public init(key: String, value: DataFileNode) {
        self.key = key
        self.value = value
    }
}

extension DataFileNode: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The file's text is never printed.
    public var description: String {
        "<data file value>"
    }

    /// A fixed placeholder. The file's text is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a value does not print the file's text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}

extension DataFileMember: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The file's text is never printed.
    public var description: String {
        "<data file member>"
    }

    /// A fixed placeholder. The file's text is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a member does not print the file's text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
