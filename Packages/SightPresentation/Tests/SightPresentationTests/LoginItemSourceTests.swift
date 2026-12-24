// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App
// Reads: Packages

/// That one file of the project reaches macOS's login items, and that no package touches the person's own defaults
/// (docs/engineering/views.md §17.2), read from every Swift file of the app and of the packages, their tests too.
///
/// A scan holds the spellings it lists. Strings and comments are left out: the scans here have the names in strings.
struct LoginItemSourceTests {
    /// The one file that may, by its path from the repository's root.
    private static let allowed = "App/LoginItem.swift"

    /// The names of the framework, and of what it adds an app to the login items with.
    private static let loginItems = ["ServiceManagement", "SMAppService", "SMLoginItemSetEnabled"]

    /// The Swift files under some folders that have one of the names in a line of code, by their paths from the
    /// repository's root, and how many files were looked at.
    private static func files(in folders: [String], naming names: [String]) throws -> (found: [String], looked: Int) {
        let root = ActivityDemoTests.root
        var found: [String] = []
        var looked = 0
        for folder in folders {
            // What a build leaves in a package, `.build`, is hidden and passed over.
            let files = try #require(FileManager.default.enumerator(
                at: root.appending(path: folder), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ))
            for case let file as URL in files where file.pathExtension == "swift" {
                looked += 1
                if try has(names, in: Data(contentsOf: file)) {
                    found.append(String(file.path.dropFirst(root.path.count + 1)))
                }
            }
        }
        return (found, looked)
    }

    /// Whether a line of code in a file has one of the names. Comments, and what stands in quotes on one line, are no
    /// code. Few files have a name at all, so only those are taken apart.
    private static func has(_ names: [String], in file: Data) -> Bool {
        guard names.contains(where: { file.firstRange(of: Data($0.utf8)) != nil }) else { return false }
        return String(bytes: file, encoding: .utf8)?.split(separator: "\n").contains { line in
            let code = line.trimmingCharacters(in: .whitespaces)
            guard !code.hasPrefix("//") else { return false }
            let bare = code.replacing(/#".*?"#|"(?:\\.|[^"\\])*"/, with: "\"\"")
            return names.contains { bare.contains($0) }
        } ?? true
    }

    @Test func `one file reaches the login items`() throws {
        let (found, looked) = try Self.files(
            in: ["App", "Packages", "Extensions", "Helper"], naming: Self.loginItems
        )
        #expect(found == [Self.allowed])
        #expect(looked > 1000, "only \(looked) files were read")
    }

    /// The app hands its defaults to `AppSettings`. A package or a test that took them itself would write into the
    /// person's own. One test may: in a process of its own it sets how scroll bars show, in a domain that lives in
    /// memory and that no file ever gets.
    @Test func `no package takes the person's own defaults, and no test but one that writes nothing`() throws {
        let inMemory = "Packages/SightUI/Tests/SightUITests/GlanceWindowTests.swift"
        let (found, looked) = try Self.files(in: ["Packages"], naming: ["UserDefaults.standard"])
        #expect(found.filter { $0 != inMemory }.isEmpty)
        #expect(looked > 1000, "only \(looked) files were read")
    }

    @Test func `the scan sees a line of code and passes over a string and a comment`() {
        for line in [
            "import ServiceManagement", "@preconcurrency import ServiceManagement",
            "import class ServiceManagement.SMAppService", "    try SMAppService.mainApp.register()",
        ] {
            #expect(Self.has(Self.loginItems, in: Data("import Foundation\n\(line)\n".utf8)), "\(line)")
        }
        for line in ["/// Through SMAppService.", #"["ServiceManagement", "Swift"]"#, "import SightCore"] {
            #expect(!Self.has(Self.loginItems, in: Data("import Foundation\n\(line)\n".utf8)), "\(line)")
        }
    }
}
