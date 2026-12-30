// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The 4× row's cells (B4): the sample day's rows as the grouper makes them, and each rule of the Destination, Sent,
/// Received and Verdict cells and of the detail strip, with a burst made to reach it.
struct ConnectionRowTests {
    /// A row's cells in one line, in the styled reading, to compare whole.
    static func cells(_ row: ConnectionRow) -> String {
        let destination = row.destination.title.reading(.styled).text + " / "
            + (row.destination.detail?.reading(.styled).text ?? "-")
        let detail = "Who " + row.detail.who.reading(.styled).text
            + " | Tool " + (row.detail.tool?.reading(.styled).text ?? "-")
            + " | Host " + (row.detail.host?.reading(.styled).text ?? "-")
            + " | " + row.detail.firstSeen.text
        return [destination, row.sent.text, row.received.text, row.verdict.text, detail].joined(separator: " | ")
    }

    /// A time of the sample day as the formatter shows it ("9:26 AM", with the system's narrow space before "AM").
    static func clock(_ hour: Int, _ minute: Int) -> String {
        Words.context.formatter.clockTime(SampleTime.at(hour, minute))
    }

    static func row(_ burst: Burst, session: SessionStart? = nil) throws -> ConnectionRow {
        try #require(ConnectionRow(burst, session: session, context: Words.context))
    }

    @Test func `the sample day's rows at 10:02 read as B4's cells, in the guide's numbers`() throws {
        let day = try SampleDay()
        let bursts = day.bursts(through: SampleTime.now).sorted { $0.firstSighting.time > $1.firstSighting.time }
        let rows = try bursts.map { burst in
            let session = day.starts.first { $0.subject.session == burst.subject.session }
            return try SampleDayBurstsTests.minute(burst.firstSighting.time) + " " + Self.cells(Self.row(
                burst,
                session: session
            ))
        }
        // Each cell is B4's, or the copy guide's where B4 differs from it; every departure from B4 is named here and
        // listed in views.md §13.7. Sizes are the guide's §7 ("4.0 KB", "0 bytes", where B4 has "4 KB" and "0"), and a
        // time is in the system's format (B4 and the guide have "09:26").
        #expect(rows == [
            // B4: In scope. The fixture's sampling provider counts no bytes, so not B4's 12 KB and 86 KB.
            "10:01 Anthropic / api.anthropic.com | Not known | Not known | In scope | "
                + "Who Claude Code · acme-api | Tool - | Host api.anthropic.com | Seen before",
            // B4: In scope, 4.1 MB, Cursor · storefront-web. Cursor is an app now, with no scope and no project
            // (M2-41). The fixture's host is github.com, B4's objects.githubusercontent.com.
            "09:58 GitHub / github.com | 4.0 KB | 4.1 MB | Allowed | "
                + "Who Cursor | Tool - | Host github.com | Seen before",
            // B4 has "Stopped"; the guide's §5 has "Stopped by you" for a hold the person kept stopped. The host is the
            // guide's (B4: files.drop-example.net), and the tool the guide's "through curl" (§8, the hold in full).
            // What was kept back is the design's later sample data ("0 of 1.2 MB", design-outcome §10; B4: "0").
            "09:40 Not recognized / files.drop.example | 0 of 1.2 MB | 0 bytes | Stopped by you | "
                + "Who Claude Code · acme-api | Tool curl | Host files.drop.example | "
                + "New · first seen \(Self.clock(9, 40))",
            // B4: In scope, 2.1 MB, 38 KB. The fixture's host is api.github.com, B4's github.com.
            "09:31 GitHub / api.github.com | 2.1 MB | 38 KB | In scope | "
                + "Who Claude Code · acme-api | Tool - | Host api.github.com | Seen before",
            // B4's row and its strip: New; Who, Tool npx, First seen. The host is the guide's (§8; B4:
            // telemetry.toolchain-example.io).
            "09:26 Toolchain telemetry / telemetry.toolchain.example | 8.0 KB | 2.0 KB | New | "
                + "Who Claude Code · acme-api | Tool npx | Host telemetry.toolchain.example | "
                + "New · first seen \(Self.clock(9, 26))",
            // B4: npm, registry.npmjs.org, 120 KB, 38 MB, In scope.
            "09:14 npm / registry.npmjs.org | 120 KB | 38 MB | In scope | "
                + "Who Claude Code · acme-api | Tool npm | Host registry.npmjs.org | Seen before",
            // B4 joins Gmail and Telegram in one row with 14 KB and 210 KB: at 4× each burst has its own row, and the
            // fixture's sampling provider counts no bytes. The fixture's Gmail host is mail.google.com, B4's
            // imap.gmail.com.
            "03:10 Telegram / api.telegram.org | Not known | Not known | In scope | "
                + "Who OpenClaw | Tool - | Host api.telegram.org | Seen before",
            "03:10 Gmail / mail.google.com | Not known | Not known | In scope | "
                + "Who OpenClaw | Tool - | Host mail.google.com | Seen before",
        ])
    }

    // MARK: Sent and Received

    @Test func `an amount is exact when known, and otherwise not known`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Destinations.github()
        let formatter = Words.context.formatter
        func cells(_ burst: Burst) -> [String] {
            [AmountCell.sent(burst, formatter: formatter).text, AmountCell.received(burst, formatter: formatter).text]
        }
        func numbers(_ burst: Burst) -> [UInt64?] {
            [AmountCell.sent(burst, formatter: formatter).bytes, AmountCell.received(burst, formatter: formatter).bytes]
        }
        let exact = Bursts.make(subject: agent, destination: github)
        #expect(cells(exact) == ["2.1 MB", "38 KB"])
        #expect(numbers(exact) == [2_100_000, 38000])
        let nothing = Bursts.make(subject: agent, destination: github, bytes: .known(ByteCounts(sent: 0, received: 0)))
        #expect(cells(nothing) == ["0 bytes", "0 bytes"])
        #expect(numbers(nothing) == [0, 0])
        // "Yet" only for a count still to be reported, never for one the provider cannot count (R5).
        let open = Bursts.make(subject: agent, destination: github, bytes: .unknown(.notReported), open: 1)
        #expect(cells(open) == ["Not known yet", "Not known yet"])
        #expect(AmountCell.sent(open, formatter: formatter).kind == .notKnownYet)
        #expect(numbers(open) == [nil, nil])
        let uncounted = Bursts.make(subject: agent, destination: github, bytes: .unknown(.notCovered), open: 1)
        #expect(cells(uncounted) == ["Not known", "Not known"])
        #expect(AmountCell.sent(uncounted, formatter: formatter).kind == .notKnown)
        for reason in [UnknownReason.notReported, .notCovered] {
            let ended = Bursts.make(subject: agent, destination: github, bytes: .unknown(reason))
            #expect(cells(ended) == ["Not known", "Not known"])
            #expect(numbers(ended) == [nil, nil])
        }
        let past = Bursts.make(
            subject: agent,
            destination: github,
            bytes: .known(ByteCounts(sent: UInt64.max, received: 1))
        )
        #expect(cells(past) == ["Not known", "1 byte"])
        #expect(numbers(past) == [nil, 1])
    }

    /// Nothing counted with a gap inside is not known, never "At least 0 bytes", as the day's ledger says it.
    @Test func `an amount of a hold with a gap inside is at least what was counted, and not known for none`() throws {
        let formatter = Words.context.formatter
        func cells(gapInside: Bool, _ sent: UInt64) throws -> [AmountCell] {
            let burst = try Bursts.make(
                subject: Subjects.registered("Claude Code"),
                destination: Destinations.drop(),
                line: Bursts.hold(.keptStoppedByYou, gapInside: gapInside),
                bytes: .known(ByteCounts(sent: sent, received: 0))
            )
            return [.sent(burst, formatter: formatter), .received(burst, formatter: formatter)]
        }
        let some = try cells(gapInside: true, 1_200_000)
        #expect(some.map(\.text) == ["At least 1.2 MB", "Not known"])
        #expect(some.map(\.kind) == [.atLeast, .notKnown])
        #expect(some.map(\.bytes) == [1_200_000, nil])
        let none = try cells(gapInside: true, 0)
        #expect(none.map(\.text) == ["Not known", "Not known"])
        #expect(none.map(\.kind) == [.notKnown, .notKnown])
        let whole = try cells(gapInside: false, 0)
        #expect(whole.map(\.text) == ["0 of 1.2 MB", "0 bytes"])
        #expect(whole.map(\.bytes) == [0, 0])
    }

    /// One connection of three was open across a gap, in a line of any class.
    @Test func `an amount counted across a gap is at least, whatever the class of line`() throws {
        let agent = try Subjects.registered("Claude Code")
        let github = try Destinations.github()
        for line in [Burst.Line.flowing, .stopped(reason: .lockdown), Bursts.hold(.allowedOnce)] {
            let across = Bursts.make(subject: agent, destination: github, line: line, connections: 3, acrossGap: 1)
            let sent = AmountCell.sent(across, formatter: Words.context.formatter)
            let received = AmountCell.received(across, formatter: Words.context.formatter)
            #expect([sent.text, received.text] == ["At least 2.1 MB", "At least 38 KB"])
            #expect([sent.kind, received.kind] == [.atLeast, .atLeast])
            #expect([sent.bytes, received.bytes] == [2_100_000, 38000])
            // Nothing counted is not known, and has no number.
            let nothing = Bursts.make(
                subject: agent,
                destination: github,
                line: line,
                connections: 3,
                bytes: .known(ByteCounts(sent: 0, received: 1)),
                acrossGap: 1
            )
            let none = AmountCell.sent(nothing, formatter: Words.context.formatter)
            #expect(none.text == "Not known" && none.kind == .notKnown && none.bytes == nil)
            #expect(AmountCell.received(nothing, formatter: Words.context.formatter).text == "At least 1 byte")
        }
    }

    // MARK: Which bursts have a row

    @Test func `a burst has a row exactly where it has a 1x sentence, an emptied hold included`() throws {
        let agent = try Subjects.registered("Claude Code")
        let lines: [Burst.Line] = [
            .flowing,
            .stopped(reason: .lockdown),
            Bursts.hold(.waiting),
            Bursts.hold(.allowedOnce),
        ]
        let watermark = Marks.watermark(at: 600)
        for line in lines {
            for connections in [0, 1] {
                let burst = try Bursts.make(
                    subject: agent,
                    destination: Destinations.drop(),
                    line: line,
                    connections: connections
                )
                let sentence = Sentence.connection(burst, at: watermark, depth: .glance, context: Words.context)
                let row = ConnectionRow(burst, session: nil, context: Words.context)
                #expect((row == nil) == (sentence == nil), "\(line), \(connections)")
                // A held line keeps its row with no connection left: its hold still happened.
                if case .held = line {
                    #expect(row != nil)
                }
            }
        }
    }
}
