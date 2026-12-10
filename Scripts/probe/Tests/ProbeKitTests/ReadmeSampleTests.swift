// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import ProbeKit
import Testing

/// The sample output in the README is made from invented values. This keeps it what the tool prints.
struct ReadmeSampleTests {
    private static let sample = InventedSystem(processes: [
        80100: InventedProcess(
            parent: 1,
            path: "/opt/example/Applications/Example Agent.app/Contents/MacOS/example-agent",
            signing: .team("com.example.agent")
        ),
        80110: InventedProcess(
            parent: 80100,
            path: "/opt/example/bin/node",
            signing: .team("com.example.node", team: "EXAMPLETM2")
        ),
        80120: InventedProcess(
            parent: 80110,
            path: "/Users/example/.example/bin/example-tool",
            signing: .adHoc("example-tool-5555")
        ),
    ])

    private func readme() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("README.md")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func `the sample in the README is what the probe prints for the invented values`() throws {
        let lines = try readme().components(separatedBy: "\n")
        let start = try #require(lines.firstIndex(of: "probe output, format 1"))
        let end = try #require(lines[start...].firstIndex(of: "```"))
        let shown = lines[start ..< end].joined(separator: "\n") + "\n"

        var output = ""
        let status = Command.run(
            arguments: ["80100"],
            source: Self.sample,
            output: { output += $0 },
            errors: { _ in }
        )
        #expect(status == Command.succeeded)
        #expect(shown == output)
    }

    @Test func `the limits the README states are the ones in the code`() throws {
        let text = try readme()
        #expect(text.contains("cut at 1024 characters and an identifier at 256"))
        #expect(text.contains("Up to 32 process ids, and up to 256 processes in a report."))
        #expect(Limits.pathCharacters == 1024)
        #expect(Limits.identifierCharacters == 256)
        #expect(Limits.pointedAtProcesses == 32)
        #expect(Limits.processes == 256)
    }
}
