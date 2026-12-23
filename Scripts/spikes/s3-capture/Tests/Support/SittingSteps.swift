// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The steps of a sitting, read from its page: the lines a person or an agent pastes. A test holds them to what the
/// tools take, so that a page and the tools cannot drift apart. No test runs a line that captures or makes traffic.
package struct SittingSteps {
    /// One line of a block of commands.
    package struct Line: Equatable {
        package var text: String
        /// The page's text between the last block, or the last blank line, and this one.
        package var before: String
        /// Which of the page's blocks it stands in, the first being 1. A block is pasted whole.
        package var block: Int
    }

    package var text: String
    package private(set) var lines: [Line] = []

    /// Reads a page of this spike's folder.
    package init(page: String) throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../..")
        try self.init(text: String(contentsOf: folder.appending(path: page).standardizedFileURL, encoding: .utf8))
    }

    package init(text: String) {
        self.text = text
        var isCommand = false
        var before = ""
        var block = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if line.hasPrefix("```") {
                isCommand.toggle()
                before = isCommand ? before : ""
                block += isCommand ? 1 : 0
            } else if isCommand {
                lines.append(Line(text: line, before: before, block: block))
            } else if !line.isEmpty {
                before = line
            }
        }
    }

    /// The arguments each use of a tool has: `./s3-lab known --truth truth > lab.json` gives `known --truth truth`.
    /// The pages quote no argument of a lab tool, so blanks alone part them.
    package func arguments(of tool: String) -> [[String]] {
        lines.flatMap { line in
            line.text.components(separatedBy: "./\(tool) ").dropFirst().map { rest in
                let end = rest.firstIndex { "|>&;".contains($0) } ?? rest.endIndex
                return rest[..<end].split(separator: " ").map(String.init)
            }
        }
    }
}
