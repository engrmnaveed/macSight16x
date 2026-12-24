// SPDX-License-Identifier: Apache-2.0

/// The two texts that go with every copy of Sight: its notices, which hold those of the software and data in it, and
/// its license (M6-18). They are the repository's own files, byte for byte.
public struct Notices: Sendable, Hashable {
    /// The files, by the names they have in the app's `Contents/Resources`: the one place that names them.
    public enum Resource: String, Sendable, CaseIterable {
        /// Who made Sight, and the notices of what is in it.
        case notice = "NOTICE"
        /// The Apache License 2.0.
        case license = "LICENSE"
    }

    /// The text of `NOTICE`.
    public let notice: String

    /// The text of `LICENSE`.
    public let license: String

    /// Reads both texts, or gives `nil` when either is missing or empty: a build without them shows no row for them,
    /// never one that opens on half.
    public init?(reading text: (Resource) -> String?) {
        guard let notice = text(.notice), let license = text(.license), !notice.isEmpty, !license.isEmpty else {
            return nil
        }
        self.notice = notice
        self.license = license
    }
}
