// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightCore
import SightExplain
@testable import SightUpdates
import Testing

extension LoopbackTests {
    /// The writer asks for this one check with a private folder. In the suite, use its two made-up releases.
    @Test static func published() async throws {
        if let folder = ProcessInfo.processInfo.environment["SIGHT_LIST_FOLDER"] {
            let data = try await readPublished(URL(filePath: folder))
            print("Read " + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
            return
        }
        let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let root = (0 ..< 5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/python3")
        process.arguments = [
            "-I", root.appending(path: "Scripts/test-make-version-list").path, "--samples", place.path,
        ]
        process.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": place.path, "GIT_ALLOW_PROTOCOL": "file",
            "DEVELOPER_DIR": ProcessInfo.processInfo
                .environment["DEVELOPER_DIR"] ?? "/Applications/Xcode.app/Contents/Developer",
        ]
        try process.run()
        defer {
            if process.isRunning {
                process.terminate()
            }
        }
        while process.isRunning {
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(process.terminationStatus == 0)
        for sample in ["first", "second", "gap"] {
            let folder = place.appending(path: sample)
            _ = try await readPublished(folder)
            if sample != "first" {
                _ = try await readPublished(folder, latest: true)
            }
            _ = try await readPublished(folder, change: sample == "gap" ? "Never listed: v" : "<title>")
        }
    }

    private struct Expected: Decodable {
        let version, build, running, notes: String
    }

    private static func readPublished(_ folder: URL, latest: Bool = false, change: String? = nil) async throws -> Data {
        let key = try String(contentsOf: folder.appending(path: "public"), encoding: .ascii)
        let expected = try JSONDecoder().decode(
            Expected.self, from: Data(contentsOf: folder.appending(path: "expected.json"))
        )
        var bytes = try Data(contentsOf: folder.appending(path: "unfinished/appcast.xml"))
        if let change {
            let marker = try #require(bytes.range(of: Data(change.utf8)))
            bytes[marker.upperBound] ^= 1
        }
        let data = bytes
        let server = try await LoopbackServer { _ in .init(body: data) }
        defer { server.stop() }
        let running = latest ? expected.build : expected.running
        let app = try MadeUpApp(asking: server.address("updates.xml"), key: key, build: running)
        defer { app.remove() }
        app.updater.start()
        app.updater.check()
        let said = try await app.reports { $0.isFind || $0 == .ended }
        try #require(server.requests.count == 1)
        if change != nil {
            try #require(said == [.failed(.listNotSigned), .ended])
            return data
        }
        let newest = try #require(UpdateRelease(version: expected.version, build: expected.build))
        try #require(said.first == .read(newest: newest, isSigned: true))
        if running == expected.build {
            try #require(said.dropFirst().first?.isNothingNewer == true)
        } else {
            let offer = try #require(said.last?.offer)
            try #require(offer.release == newest)
            try #require(offer.notes == UpdateNotes(ObservedString(expected.notes)))
        }
        return data
    }
}
