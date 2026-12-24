// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// The texts of Settings, Privacy and data, read from the files that hold them, so that a new one is read by the rules
/// for all of them (`PrivacyAndDataRuleTests`) without anybody adding it to a list.
enum PageTexts {
    private static let folder = "Packages/SightExplain/Sources/SightExplain/PrivacyAndData"

    /// Every text of the folder, with "N" where a value stands in it.
    static func all() throws -> [String] {
        let folder = Repository.root.appending(path: folder)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        return try files.flatMap { file in
            let code = try Self.code(of: String(contentsOf: file, encoding: .utf8))
            let texts = texts(in: code)
            // Each place that has a text gives one: a way of writing it that this cannot read must not pass unseen.
            try #require(texts.count == places(in: code), "a text of \(file.lastPathComponent) was not read")
            return texts
        }
    }

    /// The lines that are not comments.
    static func code(of source: String) -> String {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// How many places take a text.
    static func places(in code: String) -> Int {
        code.matches(of: /\blocalized:|\bLocalizedStringResource\(/).count
    }

    /// The text of each place, as a person reads it.
    static func texts(in code: String) -> [String] {
        let place = /(?:\blocalized:|\bLocalizedStringResource\()\s*(?:"""\n(.*?)\n\s*"""|"((?:[^"\\\n]|\\.)*)")/
            .dotMatchesNewlines()
        return code.matches(of: place).map { match in
            let written = match.output.1.map(joined) ?? String(match.output.2 ?? "")
            return written.replacing(/\\\([^)]*\)/, with: "N").replacing("\\\"", with: "\"")
        }
    }

    /// A text of several lines, without its indentation, and without the breaks that a backslash takes out.
    private static func joined(_ lines: Substring) -> String {
        lines.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.drop { $0 == " " } }
            .joined(separator: "\n")
            .replacing("\\\n", with: "")
    }
}
