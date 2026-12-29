// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// Every line of "It cannot show" in spike S7 §1 has its sentence on the help's page of limits (M6-04, "Done when"),
/// and so has every point of security-privacy §3 that speaks of what 1.0 does.
struct HelpLimitTests {
    /// A line of the spike, whole, with the part of the page that says it and the words that do.
    struct Line {
        let spike: String
        let limit: HelpLimit
        let words: String
    }

    static let lines = [
        Line(
            spike: "Process start and exit as they happen (it samples, except under processes it already watches)",
            limit: .shortPrograms,
            words: "Sight isn't told when a program starts or ends. It finds out at its next look, so a program that "
                + "comes and goes between two looks isn't seen. The programs that a recognized agent starts are "
                + "looked at as they start."
        ),
        Line(
            spike: "Connections of root and system-account processes, which includes every DNS lookup",
            limit: .otherAccounts,
            words: "Sight can't see the connections of programs in other accounts on this Mac. Many of macOS's own "
                + "services run in such accounts. macOS looks up names for programs in a service of its own, so Sight "
                + "doesn't see those lookups either."
        ),
        Line(
            spike: "The host name a program asked for. Only the address",
            limit: .names,
            words: "Sight shows the address a program is connected to. It can't see the name the program asked for"
        ),
        Line(
            spike: "Bytes sent or received per connection or per process",
            limit: .amounts,
            words: "Sight can't see the amount sent or received over a connection, or by any one app."
        ),
        Line(
            spike: "Connections that open and close between two looks, outside watched sessions",
            limit: .shortConnections,
            words: "A connection that opens and closes between two looks isn't seen."
        ),
        Line(
            spike: "Which permissions any app has been granted",
            limit: .permissions,
            words: "Sight can't see which permissions your apps have"
        ),
        Line(
            spike: "Anything at all to stop, hold or pause a connection",
            limit: .stopping,
            words: "Sight can't stop, hold or pause a connection."
        ),
    ]

    @Test func `every line of the spike has its sentence on the page`() throws {
        #expect(try SpikeS7.cannotShow().sorted() == Self.lines.map(\.spike).sorted(), "the spike's table has changed")
        for line in Self.lines {
            let text = try #require(Self.text(line.limit), "no section for: \(line.spike)")
            #expect(text.contains(line.words), "\(line.spike)")
        }
        // Each line has a part of its own.
        #expect(Set(Self.lines.map(\.limit)).count == Self.lines.count)
    }

    /// The parts that no line of the spike asks for, from the limits of looking at intervals (sampling.md §4).
    @Test func `the other parts say what else a look can't tell`() throws {
        let others = Set(HelpLimit.allCases).subtracting(Self.lines.map(\.limit))
        #expect(others == [.contents, .direction, .detours, .timeAway])
        #expect(try #require(Self.text(.contents)) == "Sight never sees what goes over a connection.")
        #expect(try #require(Self.text(.direction)).hasSuffix("Sight works it out, and can be wrong."))
        #expect(try #require(Self.text(.detours)).hasPrefix("Behind a proxy, the address Sight shows is the proxy's."))
        #expect(try #require(Self.text(.timeAway)).hasSuffix("It doesn't mean that nothing happened."))
    }

    /// The points of the document, by how each begins, and the heading that has it here. Two have none: 1.0 shows no
    /// name of a place, so there is none to hide, and says so under "Names".
    static let points: [(document: String, heading: String?)] = [
        ("Send data to a destination already in its scope", "Send your data to a place you know"),
        ("Hide a destination's name", nil),
        ("Reach another tenant of a shared address", "Share an address with something else"),
        ("Act through another program that has its own access", "Act through another program"),
        ("Run an Electron app's own signed program as Node", "Go under another app's name"),
        ("Do damage that needs no network at all", "Do harm without a connection"),
        ("Race the scanner for process lineage", "Be too quick to place"),
        ("Remove its own program's file", "Delete its own file"),
        ("Use a granted permission", "Use what you've let it use"),
        ("Read, change or delete what Sight recorded, quit Sight", "Read or change what Sight recorded"),
    ]

    @Test func `every point of what a program can still do is on its page`() throws {
        let document = try ConnectionRowNameTests.file("docs/engineering/security-privacy.md")
        let after = try #require(document.components(separatedBy: "\n## 3. ").dropFirst().first, "no section 3")
        let written = (after.components(separatedBy: "\n## ").first ?? after).components(separatedBy: "\n")
            .filter { $0.hasPrefix("- ") }.map { $0.dropFirst(2) }
        #expect(written.count == Self.points.count, "the document has other points now")
        let headings = HelpPages.whole.page(.programs)?.sections.compactMap(\.heading) ?? []
        for point in Self.points {
            #expect(written.contains { $0.hasPrefix(point.document) }, "the document lacks: \(point.document)")
            if let heading = point.heading {
                #expect(headings.contains(heading), "the page lacks: \(heading)")
            }
        }
        #expect(headings.count == Self.points.compactMap(\.heading).count)
        // A program can read the record, change it and delete it, and quit Sight. "Most", since macOS keeps some apps
        // to files of their own.
        #expect(headings.last == "Read or change what Sight recorded")
        #expect(HelpPages.whole.text(.programs, "Read or change what Sight recorded") == """
        Most programs that run in your account can read what Sight recorded, and can change or delete it. They can \
        also quit Sight.
        """)
    }

    /// What a part of the page says, in 1.0.
    private static func text(_ limit: HelpLimit) -> String? {
        let sections = HelpPages.whole.page(.limits)?.sections ?? []
        // The page begins with a section of its own, and then has one for each case.
        guard sections.count == HelpLimit.allCases.count + 1, let index = HelpLimit.allCases.firstIndex(of: limit)
        else { return nil }
        return sections[index + 1].blocks.flatMap(\.texts).joined(separator: "\n")
    }
}

/// Spike S7's own table, read from its report.
enum SpikeS7 {
    /// The lines under "It cannot show" in §1, each whole.
    static func cannotShow() throws -> [String] {
        let lines = try ConnectionRowNameTests.file("docs/engineering/spikes/S7-no-entitlement.md")
            .components(separatedBy: "\n")
        let heading = try #require(lines.firstIndex(of: "| It can show | It cannot show |"), "S7 §1 has no such table")
        // After the heading and the rule under it, up to the table's end.
        return lines[(heading + 2)...].prefix { $0.hasPrefix("|") }.map { row in
            row.split(separator: "|", omittingEmptySubsequences: false)[2].trimmingCharacters(in: .whitespaces)
        }
    }
}
