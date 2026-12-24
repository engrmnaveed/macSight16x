// SPDX-License-Identifier: Apache-2.0

/// What of Sight's record is a link to another place, as somebody makes one to keep it on another disk (M6-03).
///
/// The record then lies where the link leads. Sight deletes nothing there, since it can't know what else is, and
/// deleting the link alone would leave the data behind.
public enum UninstallRecordLink: Sendable, Hashable, CaseIterable {
    /// The data folder.
    case folder
    /// A file in it.
    case file
}
