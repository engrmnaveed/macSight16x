// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// A copy of a program that every Mac has, in a temporary folder of the test's own, signed ad hoc (`codesign --sign -`)
/// so that its signature is valid and anchored to nothing. The test removes it when done.
struct AdHocCopy {
    /// The signing tool, at the path every Mac has it.
    static let signer = "/usr/bin/codesign"

    let folder: URL
    let path: String

    /// Copies `program` into a new temporary folder under its own name, or under `name`, and signs the copy ad hoc with
    /// `identifier`, or gives `nil` if either step fails here, the folder removed.
    init?(of program: String, named name: String? = nil, identifier: String) {
        folder = FileManager.default.temporaryDirectory.appending(path: "sight-ad-hoc-" + UUID().uuidString)
        path = folder.appending(path: name ?? URL(filePath: program).lastPathComponent).path
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)) != nil,
              copyfile(program, path, nil, copyfile_flags_t(COPYFILE_ALL)) == 0,
              Self.sign(path, identifier: identifier)
        else {
            remove()
            return nil
        }
    }

    /// Signs the file at `path` ad hoc with `identifier`, in place of any signature it had: whether that worked.
    static func sign(_ path: String, identifier: String) -> Bool {
        guard let signing = try? ChildProcess(signer, ["--force", "--sign", "-", "--identifier", identifier, path])
        else { return false }
        return signing.exitStatus() == 0
    }

    /// Removes the folder and the copy.
    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
