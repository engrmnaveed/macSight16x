// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Testing

/// The tests that note every class and key a source asks the registry for stand in for `DeviceRegistry`. So they cannot
/// see what that file asks for by itself, or a source that goes around the stand-in: by calling `DeviceRegistry`
/// itself, or the registry. All but the first test here read the code for that, and `PinnedCodeTests` compares that
/// file whole.
struct DeviceRegistryTests {
    static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../Sources/SightVitals", directoryHint: .isDirectory)
        .standardizedFileURL

    /// A file's code, without the lines that are comments.
    static func code(of file: URL) throws -> String {
        try code(in: String(contentsOf: file, encoding: .utf8))
    }

    /// The code in a file's text, without the lines that are comments. A line ends where it does for the compiler: at a
    /// line feed, at a carriage return, or at both together, which Swift takes for one character. If a carriage return
    /// ended none, what follows one in a comment would be compiled and not be seen here.
    static func code(in text: String) -> String {
        text.split { ["\n", "\r", "\r\n"].contains($0) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// What the group of a pattern finds in code, in order. `\b` is the edge of a name here. By default it follows the
    /// rules for words in a text, where a dot between two letters is part of the word, and `IOKit.IOServiceOpen` one
    /// word that a pattern for its second half does not find.
    static func names(_ pattern: Regex<(Substring, Substring)>, in code: String) -> [String] {
        code.matches(of: pattern.wordBoundaryKind(.simple)).map { String($0.output.1) }
    }

    /// The lines of code in the package's sources that `isWanted` picks, by the name of their file.
    static func lines(where isWanted: (String) -> Bool) throws -> [String: [String]] {
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var found: [String: [String]] = [:]
        for case let file as URL in files where file.pathExtension == "swift" {
            let lines = try code(of: file).split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter(isWanted)
            if !lines.isEmpty {
                found[file.lastPathComponent, default: []] += lines
            }
        }
        return found
    }

    /// Every test that reads the code, the comparison with a copy included, sees it through this.
    @Test(arguments: ["\n", "\r", "\r\n"])
    func `code that follows a comment is seen, however the comment's line ends`(end: String) {
        let text = "// A comment." + end + "first()" + end + "    // Another." + end + "    second()" + end
        #expect(Self.code(in: text) == "first()\n    second()")
    }

    @Test func `a class no driver has gives no entry`() {
        let entry = DeviceRegistry.firstEntry(ofClass: "SightNoSuchClass")
        #expect(entry == nil)
    }

    @Test func `the file that calls the registry names no class and no key`() throws {
        let code = try Self.code(of: Self.sources.appending(path: "DeviceRegistry.swift"))
        // No text of its own, and of the system's constants only two, which name no class and no key.
        #expect(!code.contains("\""))
        #expect(Set(Self.names(/\b(k[A-Z]\w+)/, in: code)) == ["kIOMainPortDefault", "kCFAllocatorDefault"])
        // Every use of IOKit in it, whole: one search, for the class it was given, and one read, of the key it was
        // given. A second of either could ask for something the caller did not name.
        #expect(Self.names(/\b(IO[A-Z]\w*(?:\([^)]*\))?)/, in: code) == [
            "IOKit",
            "IOServiceMatching(className)",
            "IOServiceGetMatchingService(kIOMainPortDefault, matching)",
            "IORegistryEntryCreateCFProperty(entry.service, key as CFString, kCFAllocatorDefault, 0)",
            "IOObjectRelease(service)",
        ])
    }

    /// A source that asks `DeviceRegistry` itself goes around the finder a test gives it, and the test does not see
    /// what it asks for. So this Mac's registry is handed to two readers, as it is, and is named nowhere else. A new
    /// source adds its line here, with a test that notes what it asks its finder for.
    @Test func `two sources are handed the registry as it is, and no code asks it for anything itself`() throws {
        let uses = try Self.lines { line in
            let code = line.replacing("DeviceRegistry.Finder", with: "")
            return !Self.names(/\b(DeviceRegistry|firstEntry)\b/, in: code).isEmpty
        }
        #expect(uses.filter { $0.key != "DeviceRegistry.swift" } == [
            "BatteryRegistryReader.swift": ["read(from: { DeviceRegistry.firstEntry(ofClass: $0) })"],
            "GPUSource.swift": ["find: { DeviceRegistry.firstEntry(ofClass: $0) },"],
        ])
    }

    /// Anything but the reader of drives that needs the registry goes through `DeviceRegistry`. The fans' connection
    /// finds its driver there and reads none of its keys (`SMCConnectionTests`).
    @Test func `no other file calls the registry, but for the reader of drives and the fans' connection`() throws {
        let callers = try Self.lines { !Self.names(/\b(IO(?:Registry|Service)[A-Z]\w*)/, in: $0).isEmpty }
        #expect(Set(callers.keys) == ["DeviceRegistry.swift", "DriveReader.swift", "SMCConnection.swift"])
    }

    /// The reader of drives makes its own calls, so nothing can stand in for the registry there and note what it asks
    /// for. Its keys are constants of the public headers that it names, and it reads these and no other.
    @Test func `the reader of drives asks for one class and eight documented keys`() throws {
        let code = try Self.code(of: Self.sources.appending(path: "Disk/DriveReader.swift"))
        #expect(Self.names(/\b(IOServiceMatching(?:\([^)]*\))?)/, in: code)
            == ["IOServiceMatching(kIOBlockStorageDriverClass)"])
        // The keys of an entry, all read by one call.
        #expect(Self.names(/\bproperty\(of: \w+, ([^)]*)\)/, in: code) == [
            "kIOBlockStorageDriverStatisticsKey", "kIOMediaWholeKey", "kIOBSDNameKey",
            "kIOPropertyProtocolCharacteristicsKey",
        ])
        #expect(Self.names(/\b(IORegistryEntryCreate\w*(?:\([^)]*\))?)/, in: code)
            == ["IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)"])
        // The keys of the two dictionaries among their values.
        #expect(Self.names(/\w\??\[([^\]:]+)\]/, in: code) == [
            "kIOPropertyPhysicalInterconnectTypeKey", "kIOPropertyPhysicalInterconnectLocationKey",
            "kIOBlockStorageDriverStatisticsBytesReadKey", "kIOBlockStorageDriverStatisticsBytesWrittenKey",
        ])
    }
}
