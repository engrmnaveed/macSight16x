// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Scripts/gen-tokens refuses a `tokens.json` whose text could change the code it writes, and names the token.
///
/// Each case edits one string in a copy of `tokens.json` and runs the generator on it with `--check`, which writes
/// nothing. The JSON in the cases is as written in the file, so `\n` there is a line break in the value.
struct TokenGeneratorTests {
    /// One edit to the text of `tokens.json`, and the start of the error the generator must stop with.
    struct Edit: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let find: String
        let replace: String
        let error: String
    }

    static let edits = [
        Edit(
            testDescription: "a line break in a type group name, which goes into a doc comment",
            find: #""name": "Interface","#,
            replace: #""name": "Interface\npublic let injected = 1","#,
            error: #"type group Interface\u{A}public let injected = 1: a group name is"#
        ),
        Edit(
            testDescription: "a line break in a color's usage, which goes into a doc comment",
            find: #""usage": "Window and popover background behind content.""#,
            replace: #""usage": "Window and popover background.\npublic let injected = 1""#,
            error: "color token surface-0: its usage must be one line of printable text"
        ),
        Edit(
            testDescription: "a carriage return and a tab in a spacing token's usage",
            find: #""usage": "Gap between a glyph and its badge;"#,
            replace: #""usage": "Gap between a glyph\r\tpublic let injected = 1 // and its badge;"#,
            error: "spacing token space-0.5: its usage must be one line of printable text"
        ),
        Edit(
            testDescription: "a Unicode line separator in a usage",
            find: #""usage": "Captions, timestamps, units."#,
            replace: #""usage": "Captions public let injected = 1 timestamps, units."#,
            error: "color token ink-3: its usage must be one line of printable text"
        ),
        Edit(
            testDescription: "a bidirectional override in a usage",
            find: #""usage": "Cards, tables,"#,
            replace: #""usage": "Cards‮, tables,"#,
            error: "color token surface-1: its usage must be one line of printable text"
        ),
        Edit(
            testDescription: "a quote and a line break in a color name, which goes into a string literal",
            find: #"{ "name": "surface-2","#,
            replace: #"{ "name": "surface-2\"\npublic let injected = \"","#,
            error: #"color token surface-2"\u{A}public let injected = ": a name is"#
        ),
        Edit(
            testDescription: "a path in a color name, which becomes a file name",
            find: #"{ "name": "surface-3","#,
            replace: #"{ "name": "../surface-3","#,
            error: "color token ../surface-3: a name is"
        ),
        Edit(
            testDescription: "a terminal escape in a name, which the error shows escaped",
            find: #""name": "space-0.5""#,
            replace: #""name": "space-0.5\u001B[2J""#,
            error: #"spacing token space-0.5\u{1B}[2J: a name is"#
        ),
        Edit(
            testDescription: "a name longer than 32 characters",
            find: #""name": "space-0.5""#,
            replace: #""name": "space-0.5-and-a-name-that-goes-on-too-long""#,
            error: "spacing token space-0.5-and-a-name-that-goes-on-too-long: a name is"
        ),
        Edit(
            testDescription: "a dot in a type style name",
            find: #""name": "body-strong""#,
            replace: #""name": "body.strong""#,
            error: "type style body.strong: a name is"
        ),
        Edit(
            testDescription: "await as a name",
            find: #"{ "name": "surface-0","#,
            replace: #"{ "name": "await","#,
            error: "color token await: a name is"
        ),
        Edit(
            testDescription: "precedencegroup as a name",
            find: #"{ "name": "surface-1","#,
            replace: #"{ "name": "precedencegroup","#,
            error: "color token precedencegroup: a name is"
        ),
        Edit(
            testDescription: "an unknown alias in one theme, which the error names",
            find: ##"{ "light": "#ECEEEE", "dark": "#1F2525" }"##,
            replace: ##"{ "light": "#ECEEEE", "dark": "{surface-9}" }"##,
            error: "color token surface-2: unknown alias {surface-9} in the dark theme"
        ),
    ]

    @Test func `the generator accepts an unchanged copy of tokens.json`() throws {
        let result = try Self.generate(nil)
        #expect(result.status == 0, "\(result.output)")
    }

    @Test(arguments: edits)
    func `the generator stops on hostile text and names the token on one line`(edit: Edit) throws {
        let result = try Self.generate(edit)
        #expect(result.status == 1)
        #expect(result.output.hasPrefix("gen-tokens: error: \(edit.error)"), "\(result.output)")
        let printed = result.output.dropLast().unicodeScalars
        #expect(result.output.hasSuffix("\n") && printed.allSatisfy(Self.isShown), "one line, escaped")
    }

    /// Whether a character in the generator's output shows as itself: no line break, control or format character.
    static func isShown(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator: false
        default: true
        }
    }

    /// Runs `Scripts/gen-tokens --check` on a copy of `tokens.json` with `edit` made, and returns what it printed.
    static func generate(_ edit: Edit?) throws -> (status: Int32, output: String) {
        let root = TokensJSON.repositoryRoot
        var text = try String(contentsOf: root.appending(path: TokensJSON.path), encoding: .utf8)
        if let edit {
            let pieces = text.components(separatedBy: edit.find)
            try #require(pieces.count == 2, "the text to replace appears once in tokens.json")
            text = pieces.joined(separator: edit.replace)
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "gen-tokens-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appending(path: "tokens.json")
        try Data(text.utf8).write(to: input)

        let process = Process()
        let pipe = Pipe()
        process.executableURL = root.appending(path: "Scripts/gen-tokens")
        process.arguments = ["--check", "--tokens", input.path(percentEncoded: false)]
        process.currentDirectoryURL = root
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(bytes: output, encoding: .utf8) ?? "(output that is not UTF-8)")
    }
}
