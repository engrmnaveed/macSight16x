// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Whether this account can put another app in the place of this one without an administrator.
///
/// The library looks at the same things before it installs, and would ask for an administrator's password where it
/// finds that it can't. Its installer would then run as root, which no code but ours does (CLAUDE.md, hard rule 9). So
/// this is looked at first, at least as strictly, and where the answer is no nothing is fetched.
public enum UpdatePlace {
    /// Whether the app at this place can be replaced, and moved away, by this account as it stands now.
    ///
    /// The app and the folder around it can be written to, and a new app can get the same owner and group.
    public static func mayReplace(_ app: URL) -> Bool {
        let path = app.path(percentEncoded: false)
        let folder = app.deletingLastPathComponent().path(percentEncoded: false)
        let files = FileManager.default
        guard files.isWritableFile(atPath: path), files.isWritableFile(atPath: folder),
              let found = try? files.attributesOfItem(atPath: path),
              let owner = found[.ownerAccountID] as? NSNumber, let group = found[.groupOwnerAccountID] as? NSNumber
        else { return false }
        return canGive(owner: owner.uint32Value, group: group.uint32Value)
    }

    /// Whether this account can give a file of its own to this owner and group. It is tried on an empty file, as the
    /// library does: a list of the account's groups can be cut short.
    static func canGive(owner: uid_t, group: gid_t) -> Bool {
        let file = FileManager.default.temporaryDirectory.appending(path: "sight-owner-\(UUID().uuidString)")
        let path = file.path(percentEncoded: false)
        guard FileManager.default.createFile(atPath: path, contents: nil) else { return false }
        defer { try? FileManager.default.removeItem(at: file) }
        return chown(path, owner, group) == 0
    }
}
