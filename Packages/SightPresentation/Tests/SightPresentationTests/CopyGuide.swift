// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// The copy guide (`docs/design/copy-guide.md`), read from this checkout so that the tests cannot drift from it.
enum CopyGuide {
    static let url = ActivityDemoTests.root.appending(path: "docs/design/copy-guide.md")

    /// The rows of the first table after the line that starts with `heading`, as cells without backticks. The header
    /// and the separator line are left out.
    static func table(after heading: String) throws -> [[String]] {
        let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix(heading) }, "no line starting with \(heading)")
        let table = lines[(start + 1)...].drop { !$0.hasPrefix("|") }.prefix { $0.hasPrefix("|") }
        return table.dropFirst(2).map { line in
            line.split(separator: "|", omittingEmptySubsequences: false)
                .dropFirst()
                .dropLast()
                .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "") }
        }
    }

    /// The 09:40 line as 10:02 screens show it, from the "Two clock times" paragraph (§8).
    static func stoppedSentence() throws -> String {
        let text = try String(contentsOf: url, encoding: .utf8)
        let paragraph = try #require(
            text.components(separatedBy: "\n").first { $0.hasPrefix("**Two clock times.**") },
            "no \"Two clock times\" paragraph"
        )
        let start = try #require(paragraph.range(of: "the 09:40 line reads \""), "no 09:40 line in the paragraph")
        let rest = paragraph[start.upperBound...]
        let end = try #require(rest.range(of: "\""), "the 09:40 line is not closed")
        return String(rest[..<end.lowerBound])
    }
}
