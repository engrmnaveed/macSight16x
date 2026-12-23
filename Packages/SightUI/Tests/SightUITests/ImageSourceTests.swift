// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// How these tests draw and host views, read from their own sources (views.md §5.1): every image comes from
/// `HostedProcess`, so that glass is drawn into it whichever test ran first, and a file that names AppKit's types says
/// `import AppKit`, so that `Scripts/check-imports.swift`, which names by their paths the files that may, sees it.
/// `import SwiftUI` gives those types too.
///
/// A scan holds the spellings it lists. It does not see an AppKit value that is used without its type's name.
struct ImageSourceTests {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent()

    /// The one file that makes a renderer, by its path from the folder.
    static let factory = "HostedProcess.swift"

    /// The names these tests use that start as AppKit's do and are Foundation's.
    static let foundation: Set = ["NSAttributedString", "NSLock", "NSRange", "NSRegularExpression"]

    /// Every Swift file of these tests, by its path from the folder, without its comments and its strings: the other
    /// scans have the names they look for in strings.
    static func sources() throws -> [(path: String, code: [String])] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path())
            .filter { $0.hasSuffix(".swift") }
            .sorted()
            .map { path in
                let text = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
                return (path, NetworkSourceTests.code(text).map(withoutStrings))
            }
    }

    static func withoutStrings(_ line: String) -> String {
        line.replacing(/#".*?"#|"(?:\\.|[^"\\])*"/, with: "\"\"")
    }

    // MARK: The rules

    /// The type's name alone, so a type written out, an `init` or another name for it is found as well as a call.
    static func namesRenderer(_ line: String) -> Bool {
        line.contains("ImageRenderer")
    }

    static func appKitNames(_ line: String) -> [String] {
        line.matches(of: /\bNS[A-Z]\w*/).map { String($0.output) }.filter { !foundation.contains($0) }
    }

    // MARK: The tests

    @Test func `every image of these tests comes from the one factory`() throws {
        for (path, code) in try Self.sources() where path != Self.factory {
            for line in code where Self.namesRenderer(line) {
                Issue.record("\(path) makes a renderer of its own, not HostedProcess.renderer(of:): \(line)")
            }
        }
    }

    @Test func `the factory hosts a view before it makes the renderer`() throws {
        let code = try #require(Self.sources().first { $0.path == Self.factory }).code
        let made = code.indices.filter { code[$0].contains("ImageRenderer(") }
        #expect(made.count == 1)
        let hosted = try #require(code.firstIndex { $0.contains("AccessibilityTree.hostOnce()") })
        #expect(try hosted < #require(made.first))
    }

    @Test func `a file that names a type of AppKit's imports AppKit`() throws {
        for (path, code) in try Self.sources() where !code.contains("import AppKit") {
            for line in code {
                let names = Self.appKitNames(line)
                #expect(names.isEmpty, "\(path) reaches \(names) through another import: \(line)")
            }
        }
    }

    /// Lines that break each rule, and lines like them that do not, read as a file's are.
    @Test func `the rules fire on lines that break them and leave the others alone`() {
        let read = { (text: String) in NetworkSourceTests.code(text).map(Self.withoutStrings).joined() }
        for line in [
            "let renderer = ImageRenderer(content: view)",
            "let renderer = ImageRenderer.init(content: view)",
            "let renderer: ImageRenderer<Text> = .init(content: text)",
            "typealias Drawing = ImageRenderer",
            "print(\"drawn\", ImageRenderer(content: view).cgImage as Any)",
        ] {
            #expect(Self.namesRenderer(read(line)), "\(line)")
        }
        for line in [
            "let renderer = HostedProcess.renderer(of: view)",
            "/// `ImageRenderer.cgImage`, which draws on the GPU.",
            "let spelling = \"ImageRenderer(\"",
        ] {
            #expect(!Self.namesRenderer(read(line)), "\(line)")
        }
        for line in [
            "let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: true)",
            "let hosting = NSHostingView(rootView: view)",
            "let event = NSEvent.keyEvent(",
            "NSApp.activate()",
            "found += [\"NSLock\": NSPanel.self]",
        ] {
            #expect(!Self.appKitNames(read(line)).isEmpty, "\(line)")
        }
        for line in [
            "private let lock = NSLock()",
            "expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))",
            "fires: [\"Color(white: 0.5)\", \"NSColor.labelColor\"],",
            ##"breaks: { matches($0, #"\bColor\((red|")|NSColor|UIColor"#) },"##,
            "// SwiftUI's own `NSHostingView`",
        ] {
            #expect(Self.appKitNames(read(line)).isEmpty, "\(line)")
        }
    }
}
