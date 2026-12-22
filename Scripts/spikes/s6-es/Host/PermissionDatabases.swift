// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// Which of the places a permission database may be in was tried (spike S7's report, §4.7).
enum PermissionDatabase: String, CaseIterable, HostWord {
    /// The Mac's own, in `/Library/Application Support`.
    case systemWide
    /// The account's, where it was before macOS 27.
    case accountClassic
    /// The account's, inside one of the system's protected containers, where macOS 27.2 has it.
    case accountContainer
}

/// What trying one database came to: whether it opened, how much of its header could be read, and the error number.
struct DatabaseAttempt: Sendable, Equatable {
    var opened = false
    var headerBytes = 0
    var error: Int32 = 0

    var numbers: [Int64] {
        [opened ? 1 : 0, Int64(headerBytes), Int64(error)]
    }
}

/// The account's databases found in the system's containers, and the error number when the folder could not be listed.
struct ContainerSearch: Sendable, Equatable {
    var paths: [String] = []
    var error: Int32 = 0
}

/// Whether the permission databases can be opened at all, which decides whether grants made before an install could be
/// read. The host opens each one read only, reads its first 16 bytes, forgets them and closes it. It records whether
/// that worked and the error number, and nothing of what it read. The files are not an interface of the system's; the
/// owner approved this one test, with the spike's plan (`docs/decisions.md` #81).
enum PermissionDatabases {
    /// The length of the header's first part, the only bytes read.
    static let headerLength = 16
    /// The database's place under a Library folder's parent.
    static let place = "Library/Application Support/com.apple.TCC/TCC.db"
    static let systemWide = "/" + place
    /// The folder whose entries, each named by a UUID, are the system's protected containers.
    static let containers = "/private/var/containers/Data/ProtectedSystem"
    /// The most entries of that folder looked at.
    static let mostContainers = 1000

    static func accountClassic(home: String) -> String {
        home + "/" + place
    }

    static func attempt(_ path: String) -> DatabaseAttempt {
        let descriptor = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            return DatabaseAttempt(error: errno)
        }
        defer { Darwin.close(descriptor) }
        var header = [UInt8](repeating: 0, count: headerLength)
        let count = Darwin.read(descriptor, &header, headerLength)
        return count < 0
            ? DatabaseAttempt(opened: true, error: errno)
            : DatabaseAttempt(opened: true, headerBytes: count)
    }

    /// Looks through the containers for the account's database. A path is made from an entry's name only once the name
    /// has been read as a UUID, and then from the UUID, never from the name's text. An entry with no database in it is
    /// passed over.
    static func search(in folder: String = containers) -> ContainerSearch {
        guard let directory = opendir(folder) else {
            return ContainerSearch(error: errno)
        }
        defer { closedir(directory) }
        var found = ContainerSearch()
        for _ in 0 ..< mostContainers {
            // The end of the folder and a failure look alike but for the error number.
            errno = 0
            guard let entry = readdir(directory) else {
                found.error = errno
                break
            }
            let name = withUnsafeBytes(of: entry.pointee.d_name) { bytes in
                String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
            }
            guard let container = name.flatMap(UUID.init(uuidString:)) else {
                continue
            }
            let path = folder + "/" + container.uuidString + "/Data/" + place
            var status = stat()
            if lstat(path, &status) == 0 {
                found.paths.append(path)
            }
        }
        return found
    }
}
