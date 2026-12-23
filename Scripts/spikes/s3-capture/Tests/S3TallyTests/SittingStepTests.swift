// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S3Tally
import S3TestSupport
import Testing

/// The lines of the sittings' pages, held to what `s3-tally` takes and to the rules the pages give themselves. Nothing
/// of them is run.
struct SittingStepTests {
    private static let pages = ["SITTING-1.md", "SITTING-2.md"]

    @Test(arguments: pages) func `s3-tally takes every line that starts it`(page: String) throws {
        let uses = try SittingSteps(page: page).arguments(of: "s3-tally")
        #expect(uses.count > 4)
        for arguments in uses {
            #expect(TallyOptions.parse(arguments) != nil, "\(arguments)")
        }
    }

    @Test(arguments: pages) func `every line with sudo is the owner's, and starts tcpdump or minds the password`(
        page: String
    ) throws {
        let lines = try SittingSteps(page: page).lines.filter { $0.text.contains("sudo") }
        #expect(lines.count > 6)
        for line in lines {
            let isCapture = line.text.hasPrefix("time sudo /usr/sbin/tcpdump -i ")
            #expect(isCapture || ["sudo -v", "sudo -k"].contains(line.text), "\(line.text)")
            #expect(line.before.contains("Owner"), "\(line.text)")
        }
    }

    @Test(arguments: pages) func `no line asks for monitor mode, and every capture goes to s3-tally and has an end`(
        page: String
    ) throws {
        for line in try SittingSteps(page: page).lines where line.text.contains("sudo /usr/sbin/tcpdump") {
            let capture = try #require(line.text.components(separatedBy: " | ./s3-tally ").first)
            let words = capture.split(separator: " ")
            #expect(!words.contains("-I") && !words.contains("-r"))
            #expect(capture != line.text && words.contains("-c"), "\(line.text)")
            // To the pipe and to no file.
            #expect(capture.contains(" -w - ") && !capture.contains(">"))
        }
    }

    @Test func `sitting 2 starts from a Mac just restarted, without the interface of sitting 1`() throws {
        let first = try #require(try SittingSteps(page: "SITTING-2.md").text.split(separator: "\n").first)
        #expect(first.contains("restarted") && first.contains("`pktap0`") && first.contains("gone"))
    }

    /// What sitting 2 asks for in a line with `sudo` that comes from the Mac: each stops the line when it is not there.
    /// Neither is a name a new window has by itself, as `USER` is.
    private static let checked = ["${LINK:?not checked}", "${ACCOUNT:?not checked}"]

    @Test func `no value reaches sudo in sitting 2 that its page has not checked`() throws {
        let lines = try SittingSteps(page: "SITTING-2.md").lines.map(\.text)
        for line in lines where line.contains("sudo") {
            var rest = line
            for value in Self.checked + ["$EPOCHREALTIME"] {
                rest = rest.replacingOccurrences(of: value, with: "")
            }
            #expect(!rest.contains("$") && !rest.contains("`"), "\(line)")
        }
        for value in Self.checked {
            #expect(lines.contains { $0.contains("sudo") && $0.contains("\"\(value)\"") || $0.contains(",\(value)\"") })
        }
        // One line sets or checks each: a good value cannot be changed after it, and any other is taken away.
        for (name, check) in [
            ("LINK", "if [[ $LINK == en<-> ]]; then typeset -r LINK; print -r -- \"link $LINK\"; else unset LINK;"),
            ("ACCOUNT", "$USER != root ]]; then typeset -r ACCOUNT=$USER;"),
        ] {
            let step = try #require(lines.first { $0.contains(check) })
            #expect(step.hasPrefix("unset \(name); "))
            #expect(lines.count { $0.contains("typeset -r \(name)") || $0.contains("\(name)=") } == 1)
        }
    }

    @Test func `in sitting 2 a capture and a lab run are each pasted alone`() throws {
        let lines = try SittingSteps(page: "SITTING-2.md").lines
        let runs = lines.filter { $0.text.contains("./s3-") }
        #expect(runs.count > 20)
        for run in runs {
            #expect(lines.count { $0.block == run.block } == 1, "\(run.text)")
        }
    }

    /// An interface with other flags is another line, as is one that came or went; and no address is in the list.
    @Test func `sitting 2 lists the interfaces the same way each time it compares them`() throws {
        let lines = try SittingSteps(page: "SITTING-2.md").lines.map(\.text)
        let list = "ifconfig -a | awk '/^[a-z]/ { print $1, $2 }' "
        #expect(lines.count { $0.hasPrefix(list) } == 3 && lines.count { $0.contains("ifconfig -a") } == 3)
        let look = try #require(lines.first { $0.contains("other: ") })
        #expect(look.hasPrefix(list) && look.contains("grep -vcE '^[<>] pktap[0-9]+:'"))
    }

    /// The captures of sitting 2, by the letter of their run.
    private func captures() throws -> [String: String] {
        var captures: [String: String] = [:]
        for line in try SittingSteps(page: "SITTING-2.md").lines where line.text.contains("/usr/sbin/tcpdump") {
            let report = try #require(line.text.firstMatch(of: /> run-([a-z0-9]+)\.json; print/))
            #expect(captures.updateValue(line.text, forKey: String(report.1)) == nil, "one report for each run")
        }
        return captures
    }

    @Test func `sitting 2 changes one thing at a time`() throws {
        let runs = try captures()
        #expect(runs.keys.sorted() == ["a", "b", "c", "e1", "e2", "e3", "f", "g", "h", "i"])
        func line(_ run: String, as other: String) throws -> String {
            try #require(runs[run]).replacingOccurrences(of: "run-\(run).json", with: "run-\(other).json")
        }
        #expect(try line("b", as: "a") == runs["a"])
        #expect(try line("e2", as: "e1") == runs["e1"] && line("e3", as: "e1") == runs["e1"])
        #expect(try line("e1", as: "f").replacingOccurrences(of: " -s 384", with: "") == runs["f"])
        #expect(try line("g", as: "f").replacingOccurrences(of: " -B 512", with: "") == runs["f"])
        #expect(try line("i", as: "h").replacingOccurrences(of: "--seconds 20", with: "--seconds 60") == runs["h"])
        // One run alone writes packets to a file.
        #expect(runs.filter { $0.value.contains("--sample") }.keys.sorted() == ["c"])
        // The reader leaves soon after the lab is done, so that no run waits for the owner's Control-C.
        #expect(runs.values.allSatisfy { !$0.contains("--linger") })
    }

    @Test func `runs 1, 2 and 4 of sitting 1 come again as they were`() throws {
        let runs = try captures()
        let before = try SittingSteps(page: "SITTING-1.md").lines.map(\.text)
        for (run, number) in [("a", "1"), ("c", "2"), ("i", "4")] {
            // The account's name is checked now, and was not then: the same name all the same.
            let line = try #require(runs[run]).replacingOccurrences(of: "run-\(run).json", with: "run-\(number).json")
                .replacingOccurrences(of: "${ACCOUNT:?not checked}", with: "$USER")
            #expect(before.contains(line), "\(run)")
        }
    }
}
