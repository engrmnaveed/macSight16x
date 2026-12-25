// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import SightNet
import Testing

/// What the help pages say that Sight does (M6-04), against what it does. The names and figures of the screens are held
/// in `SightPresentation`.
struct HelpClaimsTests {
    // MARK: - A copy that looks at no connections

    /// All that such a copy says about connections: what Sight can't do or see, and never that it shows any.
    private static let withoutLooks: Set<String> = [
        "It only looks. It can't stop a connection, a program or an agent.",
        "Sight can't see the amount sent or received over a connection, or by any one app. Its figures for the network "
            + "are for the whole Mac.",
        "Sight never sees what goes over a connection.",
        "Sight can't stop, hold or pause a connection.",
        "Do harm without a connection",
        // Of the meter: that its 4 cells don't mean that the connection is full.
        "What the whole Mac sends and receives, measured against the busiest moment of the last hour. Each cell stands "
            + "for several times as much as the one before it. 4 cells don't mean that the connection is full.",
    ]

    @Test func `a copy that looks at no connections never says that it shows them`() {
        // The words of the uninstall and of “Delete everything” are theirs, and speak of what a whole copy records.
        let others = Set(
            UninstallQuestion(app: .movesForEveryAccount, isDemo: false).lines + [DeleteEverythingText.rowCaption]
        )
        for parts in HelpPart.everyMix where !parts.contains(.looks) {
            let said = Set(HelpPages(parts).everyText.filter { $0.contains("connect") })
            #expect(said.subtracting(others) == Self.withoutLooks)
        }
    }

    @Test func `that Sight only shows a connection waits for its looking at them`() throws {
        for parts in HelpPart.everyMix {
            let text = try #require(HelpPages(parts).text(.limits, "Stopping"))
            #expect(text == "Sight can't stop, hold or pause a connection."
                + (parts.contains(.looks) ? " It only shows it." : ""))
        }
    }

    // MARK: - Whose connections are seen

    /// The limit is the account a program runs in, and not that it is macOS's: many of macOS's own services run as the
    /// person, and a day shows them.
    @Test func `what can't be seen is other accounts, and not macOS`() throws {
        #expect(ProviderCapabilities.sampling.scope == .sameUser)
        #expect(try #require(HelpPages.whole.text(.limits, "Other accounts")) == """
        Sight can't see the connections of programs in other accounts on this Mac. Many of macOS's own services run in \
        such accounts. macOS looks up names for programs in a service of its own, so Sight doesn't see those lookups \
        either.
        """)
        let ofServices = HelpPages.whole.everyText.filter { $0.contains("macOS's own") }
        #expect(ofServices.count == 1, "\(ofServices)")
    }

    // MARK: - Whose a tool is

    /// A tool that the agent runs is in the agent's session, whatever it is signed in to. What the agent only asks of
    /// a program that ran already is that program's.
    @Test func `a tool that an agent runs is the agent's, and an app that was open is not`() throws {
        var mac = try MadeMac()
        let app = mac.start(mac.key(200), "/Applications/Example Browser.app/Contents/MacOS/Example Browser", at: 0)
        let agent = mac.start(mac.key(300), MadeMac.agentPath, at: 1)
        mac.open()
        // How many are in the agent's session besides the agent.
        #expect(mac.snapshot.sessions.map(\.counts.membersRunning) == [0])
        let tool = mac.start(mac.key(301, started: 1), "/usr/local/bin/example-cloud", of: agent, at: 2)
        #expect(mac.snapshot.sessions.map(\.counts.membersRunning) == [1])
        // Another tab, say: a process of the app's own.
        mac.start(mac.key(201, started: 1), "/Applications/Example Browser.app/Contents/MacOS/Helper", of: app, at: 3)
        #expect(mac.snapshot.sessions.map(\.counts.membersRunning) == [1])
        mac.exit(tool, at: 4)
        #expect(mac.snapshot.sessions.map(\.counts.membersRunning) == [0])

        #expect(HelpPages.whole.text(.programs, "Act through another program") == """
        An agent can use something that has access of its own: a browser that is open already, an app that does what \
        it's asked, or a service on the internet that does the work there. Sight then shows the other program and not \
        the agent, or nothing at all. If the agent itself runs a tool that is signed in to a service, Sight shows that \
        as the agent's, but not what the tool did there.
        """)
        // The page before says the same of a session.
        #expect(HelpPages.whole.text(.shows, "Agents")?.contains(
            "what the agent and the tools it ran were connected to"
        ) == true)
    }

    // MARK: - An update under way

    /// An update that is being installed can't be canceled, and an uninstall then ends before it began (updates.md
    /// §4.5).
    @Test func `an update that is being installed is not said to be canceled`() throws {
        let text = try #require(HelpPages.whole.text(.removing, "Good to know"))
        #expect(text.hasPrefix("""
        If an update is on its way when you uninstall, it's canceled first. If it's being installed already, Sight \
        asks you to try again when it has finished.
        """))
        // What it asks is what the page says that it does.
        let notice = UninstallNotice(.updateUnderWay)
        #expect(notice.lines.contains("An update is being installed. Try again when it has finished."))
    }
}
