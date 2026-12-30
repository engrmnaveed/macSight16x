// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// The lab's own temporary folder, with a copy of the lab's program for each stand-in.
struct LabFolder: Sendable {
    /// The folder as the system names it, with no link in it: a program's path is compared with the one it reports.
    private let path: String

    /// What the names of these folders begin with.
    static let prefix = "sight-traffic-lab-"

    /// Where the folder with a number is, or would be.
    static func url(of number: UUID) -> URL {
        FileManager.default.temporaryDirectory.appending(path: prefix + number.uuidString)
    }

    /// Makes the folder and copies the program at a path into it.
    init(program: String) throws {
        let manager = FileManager.default
        let folder = Self.url(of: UUID())
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        guard let real = realpath(folder.path(percentEncoded: false), nil) else {
            throw LabFailure.notMade("the lab's folder")
        }
        defer { free(real) }
        path = String(cString: real)
        do {
            for name in StandInName.allCases {
                let copy = URL(filePath: path(of: name))
                try manager.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.copyItem(atPath: program, toPath: copy.path(percentEncoded: false))
            }
        } catch {
            remove()
            throw error
        }
    }

    /// Where a stand-in's program is.
    func path(of name: StandInName) -> String {
        path + "/" + name.path
    }

    /// Where the browser's bundle is.
    var browserBundle: String {
        path + "/" + StandInName.browserBundle
    }

    /// Removes it.
    func remove() {
        try? FileManager.default.removeItem(atPath: path)
    }
}
