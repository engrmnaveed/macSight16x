// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// The line of `SITTING-1.md` that counts the names `tcpdump` prints for the sample file. Its second half is run here
/// as it stands in the steps, by `/usr/bin/awk`, on lines typed below. The first half is only compared: no test starts
/// `tcpdump`.
struct SittingLineTests {
    private static let steps = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../SITTING-1.md").standardizedFileURL

    /// The two halves of the line: what reads the file, and the program that counts.
    private func halves() throws -> (reader: String, counter: String) {
        let text = try String(contentsOf: Self.steps, encoding: .utf8)
        let lines = text.split(separator: "\n").filter { $0.contains("tcpdump") && $0.contains("| LC_ALL=C awk '") }
        #expect(lines.count == 1)
        let parts = try #require(lines.first).components(separatedBy: " | LC_ALL=C awk '")
        try #require(parts.count == 2 && parts[1].hasSuffix("'") && parts[1].filter { $0 == "'" }.count == 1)
        return (parts[0], String(parts[1].dropLast()))
    }

    /// What the counting program prints for these lines.
    private func count(_ lines: [String]) throws -> String {
        let awk = Process()
        awk.executableURL = URL(fileURLWithPath: "/usr/bin/awk")
        awk.arguments = try [halves().counter]
        awk.environment = ["LC_ALL": "C"]
        let input = Pipe()
        let output = Pipe()
        awk.standardInput = input
        awk.standardOutput = output
        try awk.run()
        try input.fileHandleForWriting.write(contentsOf: Data(lines.map { $0 + "\n" }.joined().utf8))
        try input.fileHandleForWriting.close()
        let printed = try output.fileHandleForReading.readToEnd() ?? Data()
        awk.waitUntilExit()
        #expect(awk.terminationStatus == 0)
        return String(bytes: printed, encoding: .utf8) ?? ""
    }

    private func counts(
        all: Int, lab: Int = 0, curl: Int = 0, quality: Int = 0, other: Int = 0, none: Int = 0
    ) -> String {
        "all \(all) s3-lab \(lab) curl \(curl) networkQuality \(quality) other \(other) no name \(none)\n"
    }

    @Test func `the first half reads the one file and nothing else`() throws {
        #expect(try halves().reader == "/usr/sbin/tcpdump -n -q -t -k N -r sample.pcapng 2>/dev/null")
    }

    @Test(.timeLimit(.minutes(10))) func `a program is counted by either of the two names a packet has`() throws {
        let ofLab = [
            "() (proc s3-lab, eproc s3-lab) IP 192.0.2.10.50000 > 198.51.100.20.80: tcp 0",
            "() (proc s3-lab, eproc ) IP 192.0.2.10.50000 > 198.51.100.20.80: tcp 0",
            "() (proc , eproc s3-lab) IP 192.0.2.10.50000 > 198.51.100.20.80: tcp 0",
            "(proc s3-lab) IP 192.0.2.10.50000 > 198.51.100.20.80: tcp 0", "(eproc s3-lab) IP6 a",
        ]
        #expect(try count(ofLab) == counts(all: 5, lab: 5))
        #expect(try count(["() (proc curl, eproc s3-lab) IP a", "(eproc networkQuality) IP a"])
            == counts(all: 2, curl: 1, quality: 1))
        #expect(try count(["() (proc , eproc ) IP a", "() IP a", "() UNSUPPORTED", "\t0x0000:  9c00 0000"])
            == counts(all: 3, none: 3))
        #expect(try count([]) == counts(all: 0))
    }

    @Test(.timeLimit(.minutes(10))) func `any other program is counted as other, and is not named`() throws {
        let others = [
            "() (proc s3-lab, eproc stranger) IP a", "() (proc stranger, eproc s3-lab) IP a", "(eproc stranger) IP a",
            "() (proc , eproc stranger) IP a", "(proc stranger) IP a", "(proc s3-lab2) IP a", "(proc my s3-lab) IP a",
            "(proc strange, r) x, eproc s3-lab) IP a", "(proc stranger", "(proc s3-lab, proc stranger) IP a",
        ]
        for line in others {
            #expect(try count([line]) == counts(all: 1, other: 1), "\(line)")
        }
    }
}
