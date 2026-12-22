// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Testing

/// The tests that note every class and key a source asks the registry for stand in for `DeviceRegistry`. So they cannot
/// see what that file asks for by itself, or a source that goes around it. The last two tests here read the code for
/// both.
struct DeviceRegistryTests {
    static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../Sources/SightVitals", directoryHint: .isDirectory)
        .standardizedFileURL

    /// A file's code, without the lines that are comments.
    static func code(of file: URL) throws -> String {
        try String(contentsOf: file, encoding: .utf8)
            .split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test func `a class no driver has gives no entry`() {
        let entry = DeviceRegistry.firstEntry(ofClass: "SightNoSuchClass")
        #expect(entry == nil)
    }

    @Test func `the file that calls the registry names no class and no key`() throws {
        let code = try Self.code(of: Self.sources.appending(path: "DeviceRegistry.swift"))
        // No text of its own, and of the system's constants only two, which name no class and no key.
        #expect(!code.contains("\""))
        #expect(Set(code.matches(of: /\bk[A-Z]\w+/).map { String($0.output) })
            == ["kIOMainPortDefault", "kCFAllocatorDefault"])
        // The one call that reads takes one key. Others copy an entry whole or search beyond it.
        #expect(Set(code.matches(of: /\bIORegistry\w+/).map { String($0.output) })
            == ["IORegistryEntryCreateCFProperty"])
    }

    /// The drives' reader uses documented keys only (docs/engineering/vitals/disk.md) and the battery's has a test of
    /// its keys of its own. Anything else that needs the registry goes through `DeviceRegistry`.
    @Test func `no other file calls the registry, but for the readers of drives and of the battery`() throws {
        let files = try #require(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
        var callers: Set<String> = []
        for case let file as URL in files where file.pathExtension == "swift" {
            if try Self.code(of: file).contains(/\bIO(Registry|Service)[A-Z]\w*\(/) {
                callers.insert(file.lastPathComponent)
            }
        }
        #expect(callers == ["DeviceRegistry.swift", "DriveReader.swift", "BatteryRegistryReader.swift"])
    }
}
