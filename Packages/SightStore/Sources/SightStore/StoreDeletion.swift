// SPDX-License-Identifier: Apache-2.0

/// What deleting a database's files came to (`StoreFiles.delete()`).
public enum StoreDeletion: Sendable, Hashable {
    /// Every file is gone, and so is their folder, or nothing is left in it.
    case deleted
    /// Every file is gone. The folder holds something that the store did not make, and stays.
    case deletedButNotFolder
    /// The files lie behind a link, and nothing was deleted.
    case linked(StoreLink)
    /// Something of them is still there.
    case failed
}

/// What of a database is a link to another place. The store works through one, so what it wrote lies where it leads,
/// and deleting the link would leave that there.
public enum StoreLink: Sendable, Hashable, CaseIterable {
    /// The folder.
    case folder
    /// A file in it.
    case file
}
