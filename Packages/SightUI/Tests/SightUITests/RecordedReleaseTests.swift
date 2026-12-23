// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// The references are compared only on the macOS release that drew them, which `References/recorded.json` names. If
/// that file is lost or damaged, no release is the right one and every comparison is skipped, on every machine. These
/// tests are never skipped for the release, so such a run fails.
struct RecordedReleaseTests {
    @Test(.enabled(if: !ReferenceImages.isRecording, "A recording run writes recorded.json."))
    func `recorded.json says which release drew the references`() throws {
        let release = try ReferenceImages.Recorded.release(in: ReferenceImages.folder)
        #expect(ReferenceImages.recordedRelease == release)
    }

    @Test(arguments: [
        nil, "", "not JSON", "{}", #"{"macOS": null}"#, #"{"macOS": 27.2}"#, #"{"macOS": ""}"#, #"{"macOS": "27"}"#,
        #"{"macOS": "27.2.1"}"#, #"{"macOS": "macOS 27.2"}"#, #"{"macOS": "27.2\n"}"#, #"{"release": "27.2"}"#,
    ])
    func `a file that is missing, damaged or names no release is refused`(_ text: String?) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-recorded-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try text.map { try Data($0.utf8).write(to: folder.appending(path: "recorded.json")) }
        #expect(throws: ReferenceImages.NoRecordedRelease()) {
            try ReferenceImages.Recorded.release(in: folder)
        }
    }

    @Test
    func `what a recording run writes is read back`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-recorded-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let release = ReferenceImages.release
        try ReferenceImages.Recorded(macOS: release).write(to: folder.appending(path: "recorded.json"))
        #expect(try ReferenceImages.Recorded.release(in: folder) == release)
    }
}
