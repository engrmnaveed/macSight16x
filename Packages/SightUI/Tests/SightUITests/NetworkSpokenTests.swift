// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// What VoiceOver reads for the destinations ledger and the help tags of the cells that can be cut (views.md §15.3),
/// word for word: the views attach these and compose nothing themselves. Whether a view attaches the right one is for
/// the by-ear pass (M1-17), as for the other sections.
struct NetworkSpokenTests {
    /// What VoiceOver reads for a sample row.
    private func label(_ id: String) throws -> String {
        let row = try #require(NetworkSamples.rows.first { $0.id.rawValue == id }, "\(id)")
        return NetworkSpoken.row(row).label
    }

    private func row(_ id: String) throws -> NetworkRow {
        try #require(NetworkSamples.rows.first { $0.id.rawValue == id }, "\(id)")
    }

    /// A row is one element that reads its cells in column order from the plain readings, the category first on every
    /// row, even the rows that do not name it on screen.
    @Test func `a service's row reads its cells in column order`() throws {
        let anthropic = try label("anthropic")
        let pypi = try label("pypi")
        let toolchain = try label("toolchain-telemetry")
        let gmail = try label("gmail")
        #expect(anthropic == "Model providers, Anthropic, Anthropic, Used by aider, Cursor, and Claude Code, "
            + "Data today At least 13 MB, First seen Seen before, Allowed")
        #expect(pypi == "Package registries, PyPI, Python Software Foundation, "
            + "Used by Claude Code, Data today At least 2.1 MB, First seen Seen before, In scope")
        #expect(toolchain == "Analytics, Toolchain telemetry, Example Toolchain, "
            + "Used by Claude Code, Data today At least 10 KB, First seen New today, 9:26\u{202F}AM, New")
        #expect(gmail == "Messaging, Gmail, Google, Used by OpenClaw and Mail, "
            + "Data today At least 14 MB, First seen Seen before, Allowed")
        #expect(NetworkSpoken.row(NetworkSamples.wholeRow).label == "Model providers, Anthropic, Anthropic, "
            + "Used by Claude Code, Data today 13 MB, First seen Seen before, In scope")
    }

    @Test func `a place's row reads its title and its second line`() throws {
        let drop = try label("files-drop")
        let another = try label("another-account")
        let browsers = try label("browsers")
        #expect(drop == "Unrecognized, files.drop.example, "
            + "An address Sight doesn't recognize. Owner not known., Used by Claude Code, Data today Not known, "
            + "First seen New today, 9:40\u{202F}AM, Stopped by you")
        #expect(another == "Unrecognized, Another account on this Mac, 192.0.2.17, "
            + "Used by Not known, Data today At least 12 KB sent, First seen Not known, Seen only")
        #expect(browsers == "Browsers, Not kept, "
            + "Sight doesn't keep what browsers are connected to., Used by Safari, Data today At least 92 MB, "
            + "First seen Not kept, Allowed")
        let nothing = NetworkSamples.stoppedRow(data: NetworkSamples.nothingSent)
        #expect(NetworkSpoken.row(nothing).label.contains("Data today Nothing sent, "))
    }

    /// An amount that is not known is read as the words it arrives as, never as zero.
    @Test func `an amount that is not known is never read as zero`() throws {
        let drop = try label("files-drop")
        #expect(drop.contains("Data today Not known, First seen New today"))
        let notKnown = NetworkSamples.rows.filter { $0.data.kind == .notKnown }
        #expect(notKnown.map(\.id.rawValue) == ["files-drop"])
        for row in notKnown {
            #expect(!NetworkSpoken.row(row).label.contains("Data today 0"), "\(row.id.rawValue)")
        }
    }

    /// The reading is the plain reading, whatever the drawn text is: a hostile host reaches VoiceOver as it was given,
    /// in the row's one element.
    @Test func `the plain reading is read, for any name`() {
        let hostile = "**x** [a](b) `c` %@ \u{202E}evil"
        let row = NetworkRow(
            id: NetworkRow.Identity("hostile"), group: NetworkSamples.unrecognized, form: .place,
            title: ActivityCellText(text: "drawn", names: [], spoken: hostile, style: .data),
            titleContent: .host, detail: nil, users: NetworkSamples.users([.other], "Zed"),
            data: NetworkSamples.notKnown, firstSeen: "Not known", status: .allowed, statusText: "Allowed"
        )
        #expect(NetworkSpoken.row(row).label == "Unrecognized, \(hostile), Used by Zed, Data today Not known, "
            + "First seen Not known, Allowed")
        #expect(NetworkSpoken.help(row).title == hostile && NetworkSpoken.help(row).detail == nil)
    }

    /// The help tags are the whole plain readings of the cells that can be cut. A service and its owner share one.
    @Test func `each cell that can be cut has its whole plain reading as its help tag`() throws {
        let anthropic = try row("anthropic")
        let drop = try row("files-drop")
        #expect(NetworkSpoken.help(anthropic) == NetworkHelp(
            service: "Anthropic, Anthropic", title: "Anthropic", detail: "Anthropic",
            users: "aider, Cursor, and Claude Code", firstSeen: "Seen before", status: "Allowed"
        ))
        let place = NetworkSpoken.help(drop)
        #expect(place.title == "files.drop.example")
        #expect(place.detail == "An address Sight doesn't recognize. Owner not known.")
        #expect(place.status == "Stopped by you")
    }

    @Test func `the headers and the card are named in the frame's words`() {
        #expect(NetworkText.ledger == "Destinations by service") // B9's aria-label
        #expect(NetworkText.columnCategory == "Category")
        #expect(NetworkText.columnService == "Service")
        #expect(NetworkText.columnUsedBy == "Used by")
        #expect(NetworkText.columnData == "Data today")
        #expect(NetworkText.columnFirstSeen == "First seen")
        #expect(NetworkText.columnStatus == "Status")
        #expect(NetworkSpoken.header("Data today") == SpokenElement(label: "Data today"))
        #expect(NetworkText.labelled("Used by", "Claude Code") == "Used by Claude Code")
        #expect(NetworkText.moreUsers("2") == "+2")
        #expect(NetworkText.atLeastMoreUsers("63") == "63+")
    }

    @Test func `the unavailable state reads its title, then its detail`() {
        #expect(
            NetworkSpoken.unavailable(NetworkSamples.unavailable)
                == SpokenElement(label: "Connections aren't visible yet.")
        )
        #expect(NetworkSpoken.unavailable(NetworkSamples.unavailableFramed) == SpokenElement(
            label: "Connections aren't visible yet. Turn on network visibility to see who your Mac is talking to."
        ))
    }

    /// What may have been missed is heard with "nothing", in the same element.
    @Test func `an empty day reads its title, its detail and what may have been missed`() {
        #expect(NetworkSpoken.empty(NetworkSamples.empty) == SpokenElement(
            label: "Nothing yet. Destinations appear here as soon as something on your Mac goes online."
        ))
        #expect(NetworkSpoken.empty(NetworkSamples.emptyWithGaps) == SpokenElement(
            label: "Sight has seen nothing go online today. Sight wasn't running from 3:25\u{202F}AM to "
                + "7:41\u{202F}AM, so any connections made then may not be counted. Sight looks every 5 seconds, so "
                + "short connections can be missed."
        ))
        #expect(NetworkText.loading == "Loading destinations")
    }
}
