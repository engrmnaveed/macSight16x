// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A folder of its own under the system's temporary folder, removed when the value goes away. Tests never write to
/// Application Support.
///
/// **A test with more than twenty cases that each open a store is `.serialized`.** Swift Testing begins every case of
/// every test at once, however few cores there are, and an open store holds five descriptors. Together the tests came
/// to 11,000. Under a limit of 10,240 (`OPEN_MAX`) they then fail wherever the next file is opened.
final class TemporaryFolder: Sendable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "SightStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// A file in the folder.
    func file(_ name: String) -> URL {
        url.appending(path: name)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}
