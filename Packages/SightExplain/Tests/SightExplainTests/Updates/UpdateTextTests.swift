// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// Every sentence about updates, word for word: the maintainer reads them here, and `docs/engineering/views.md` §19
/// lists them.
struct UpdateTextTests {
    private static let running = release("1.0.0", 3)
    private static let next = release("1.0.1", 4)

    private static func release(_ version: String, _ build: Int) -> UpdateRelease {
        UpdateRelease(version: version, build: String(build))! // A test's own fixed text.
    }

    /// A clock of 24 hours in US English, as the copy guide writes times.
    private static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US@hours=h23"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
    )

    /// 12 March 2026, 10:02 in UTC.
    private static let now = Date(timeIntervalSince1970: 1_773_309_720)
    private static let hour: TimeInterval = 3600

    // MARK: - The sentence that stands under the switch

    /// One text for the first run, Settings and the help page. Each word of it is a promise about what a check says.
    @Test func `the sentence under the switch says what a check says, and that the server sees the address`() {
        #expect(
            UpdateText.whatACheckSends == "Once a day. A check says which version of Sight you have, and nothing else "
                + "about this Mac. The server also sees your internet address, as any server does."
        )
        #expect(UpdateText.checkAutomatically == "Check for updates automatically")
    }

    /// What nobody can keep from a server, on the help page right after the sentence above.
    @Test func `the help page says what else the server learns`() {
        #expect(UpdateText.whatElseTheServerSees
            == "It also sees when a check came, and can tell roughly which version of macOS you have.")
    }

    /// The rest of what the help page alone says: to whom a check goes, when, how to stop it, and what whoever is
    /// asked could do.
    @Test func `the help page says where a check goes and what it can't tell`() {
        #expect(UpdateText.whereACheckGoes(host: "a.example") == "The check goes to a.example.")
        #expect(UpdateText.whenTheFirstCheckComes
            == "The first check comes after Sight has shown you the switch for it, unless you ask for one sooner.")
        #expect(UpdateText.howToTurnChecksOff
            == "You can turn it off in Settings, under General. Then Sight checks only when you ask.")
        #expect(UpdateText.whoCanHoldAVersionBack == "Whoever runs the update address can hold a new version back. "
            + "Sight then finds none, and can't tell that from there being no new version.")
        #expect(UpdateText.howToCompare
            == "You can compare for yourself: the download page has the newest version that is out.")
    }

    @Test func `what leaves this Mac names the host and ends with the same sentence`() {
        let end = "The server also sees your internet address, as any server does."
        #expect(UpdateText.updateChecks == "App update checks")
        #expect(UpdateText.whatLeaves(host: "updates.example.com")
            == "Sight's version, to updates.example.com. \(end)")
        #expect(UpdateText.whatACheckSends.hasSuffix(end))
    }

    /// The host is read from the app's own file, which anyone can edit in a copy of their own.
    @Test(arguments: [
        "", "example", "a b.com", "updates.example.com/1", "updates.example.com.", ".example.com", "a..com",
        "Updates.example.com", "updates.example.com\n", "\u{202E}moc.elpmaxe", "-a.example.com", "a-.example.com",
        "updates.example.com:8443", String(repeating: "a", count: 250) + ".com",
    ])
    func `a host of another shape is not named`(host: String) {
        #expect(UpdateText.whatLeaves(host: host) == nil)
    }

    // MARK: - Versions and the last check

    @Test func `a version is named by its three numbers`() {
        #expect(UpdateText.versionTitle(Self.running) == "Version 1.0.0")
        #expect(UpdateText.version(Self.running) == "Version 1.0.0.")
        #expect(UpdateText.isAvailable(Self.next, over: Self.running) == "Version 1.0.1 is available.")
        #expect(UpdateText.youHave(Self.running, beside: Self.next) == "You have version 1.0.0.")
    }

    /// A candidate says the same three numbers as the release it was for. Only the build number tells them apart.
    @Test func `two releases with the same three numbers are named with their build numbers`() {
        let candidate = Self.release("1.0.1", 3)
        #expect(UpdateText.isAvailable(Self.next, over: candidate) == "Version 1.0.1 (4) is available.")
        #expect(UpdateText.youHave(candidate, beside: Self.next) == "You have version 1.0.1 (3).")
        #expect(UpdateText.updateTo(Self.next, from: candidate) == "Update to version 1.0.1 (4)…")
    }

    @Test(arguments: [
        (-1, "Last checked today at 09:02."), (-24, "Last checked yesterday at 10:02."),
        (-24 * 11, "Last checked Mar 1 at 10:02."), (-24 * 300, "Last checked May 16, 2025 at 10:02."),
    ])
    func `the last check is a day and a time`(hours: Double, line: String) {
        let date = Self.now.addingTimeInterval(hours * Self.hour)
        #expect(UpdateText.lastChecked(date, now: Self.now, formatter: Self.formatter) == line)
    }

    @Test func `the short lines of the updates row`() {
        #expect(UpdateText.upToDate == "Up to date.")
        #expect(UpdateText.notChecked == "Not checked yet.")
        #expect(UpdateText.checking == "Checking…")
    }

    // MARK: - Limits

    @Test func `a copy that cannot be updated says why`() {
        #expect(UpdateText.limit(.builtFromSource)
            == "This copy was built from source. It doesn't check for updates.")
        #expect(UpdateText.limit(.notInApplications) == "Move Sight to Applications first.")
    }

    // MARK: - A newer version that this Mac can't take

    private static let obstacles: [UpdateObstacle] = [
        .needsNewerMacOS(from: UpdateMacOS("27.0")), .needsNewerMacOS(from: nil),
        .needsOlderMacOS(upTo: UpdateMacOS("26.4")), .needsOlderMacOS(upTo: nil), .needsAppleSilicon, .notSaid,
    ]

    @Test func `a newer version that this Mac can't take says what it needs`() {
        #expect(Self.obstacles.map { UpdateText.outOfReach(Self.next, $0, over: Self.running) } == [
            "Version 1.0.1 needs macOS 27 or later.",
            "Version 1.0.1 needs a newer version of macOS.",
            "Version 1.0.1 needs macOS 26.4 or earlier.",
            "Version 1.0.1 needs an older version of macOS.",
            "Version 1.0.1 needs a Mac with Apple silicon.",
            "Version 1.0.1 is available, but Sight can't install it by itself.",
        ])
        #expect(UpdateText.outOfReach(Self.next, .notSaid, over: Self.release("1.0.1", 3))
            == "Version 1.0.1 (4) is available, but Sight can't install it by itself.")
    }

    // MARK: - What went wrong

    @Test func `each fault has one plain line`() {
        let lines = UpdateFault.allCases.map { UpdateText.fault($0, release: Self.next, running: Self.running) }
        #expect(lines == [
            "Couldn't check.",
            "The list of versions didn't carry Sight's signature, so it wasn't used.",
            "Couldn't download version 1.0.1.",
            "The download didn't carry Sight's signature, so it wasn't installed.",
            "Couldn't install version 1.0.1.",
            "This account can't replace Sight. An administrator can install the new version.",
        ])
    }

    @Test func `a fault with no version to name still reads as a sentence`() {
        #expect(UpdateText.fault(.downloadFailed, release: nil, running: Self.running)
            == "Couldn't download the new version.")
        #expect(UpdateText.fault(.installFailed, release: nil, running: Self.running)
            == "Couldn't install the new version.")
    }

    // MARK: - The window and what can be pressed

    @Test func `the window's sentences`() {
        #expect(UpdateText.windowTitle == "Update \(SightProduct.name)")
        #expect(UpdateText.checkingForNewer == "Checking for a newer version…")
        #expect(UpdateText.noNewerFound == "No newer version was found.")
        #expect(UpdateText.whatChanged == "What changed")
        #expect(UpdateText.releaseNotes == "Release notes")
        #expect(UpdateText.whatHappens == "Sight downloads it, then closes and opens again.")
        #expect(UpdateText.downloading(Self.next, over: Self.running) == "Downloading version 1.0.1.")
        #expect(UpdateText.unpacking(Self.next, over: Self.running) == "Unpacking version 1.0.1.")
        #expect(UpdateText.installing(Self.next, over: Self.running)
            == "Installing version 1.0.1. Sight closes and opens again.")
        #expect(UpdateText.amount("4.2 MB", of: "12 MB") == "4.2 MB of 12 MB")
    }

    @Test func `the actions and the menu's lines`() {
        #expect(UpdateText.checkForUpdates == "Check for updates…")
        #expect(UpdateText.updateTo(Self.next, from: Self.running) == "Update to version 1.0.1…")
        #expect(UpdateAction.allCases.map(\.title) == [
            "Check now", "Update…", "Update and reopen", "Not now", "Cancel", "Try again", "Open the download page",
            "Close",
        ])
    }

    // MARK: - The voice

    /// Every fixed line here, and one of each that takes a value.
    private static var everyLine: [String] {
        [
            UpdateText.whatACheckSends, UpdateText.checkAutomatically, UpdateText.whatLeaves(host: "a.example") ?? "",
            UpdateText.updateChecks, UpdateText.versionTitle(running), UpdateText.version(running),
            UpdateText.isAvailable(next, over: running),
            UpdateText.youHave(running, beside: next), UpdateText.lastChecked(now, now: now, formatter: formatter),
            UpdateText.upToDate, UpdateText.notChecked, UpdateText.checking, UpdateText.windowTitle,
            UpdateText.checkingForNewer, UpdateText.noNewerFound, UpdateText.whatChanged, UpdateText.releaseNotes,
            UpdateText.whatHappens,
            UpdateText.downloading(next, over: running), UpdateText.unpacking(next, over: running),
            UpdateText.installing(next, over: running), UpdateText.checkForUpdates,
            UpdateText.updateTo(next, from: running), UpdateText.whatElseTheServerSees,
            UpdateText.whereACheckGoes(host: "a.example") ?? "", UpdateText.whenTheFirstCheckComes,
            UpdateText.howToTurnChecksOff, UpdateText.whoCanHoldAVersionBack, UpdateText.howToCompare,
        ]
            + obstacles.map { UpdateText.outOfReach(next, $0, over: running) }
            + UpdateLimit.allCases.map(UpdateText.limit)
            + UpdateFault.allCases.map { UpdateText.fault($0, release: next, running: running) }
            + UpdateAction.allCases.map(\.title)
    }

    /// The list people read and approve, `docs/engineering/views.md` §19.3, has each line as it is here.
    @Test func `every line is in the list of words`() throws {
        let views = try ConnectionRowNameTests.file("docs/engineering/views.md")
        let start = try #require(views.range(of: "\n### 19.3 "), "views.md has no §19.3")
        let list = views[start.upperBound...].prefix { $0 != "#" }
        for line in Self.everyLine {
            #expect(list.contains(line.replacing("a.example", with: "{host}")), "\(line)")
        }
    }

    /// The copy guide's voice (§1): calm, no word of the system's, and nothing that sounds like macOS's own pane.
    @Test(arguments: [
        "!", "warning", "alert", "danger", "secure", "safe", "protected", "allow", "grant", "authorize",
        "Software Update", "16xBrains", "please", "error", "failed",
    ])
    func `no line shouts, promises safety or sounds like the system`(word: String) {
        for line in Self.everyLine {
            #expect(line.range(of: word, options: .caseInsensitive) == nil, "\(line)")
        }
    }

    /// The help page names macOS as something a server can tell, and a newer version as what it needs.
    @Test func `only the help page's line and what a newer version needs name macOS`() {
        let lines = Self.everyLine.filter { $0.range(of: "macOS", options: .caseInsensitive) != nil }
        let needs = Self.obstacles.prefix(4).map { UpdateText.outOfReach(Self.next, $0, over: Self.running) }
        #expect(lines == [UpdateText.whatElseTheServerSees] + needs)
    }

    @Test func `no line is empty, and each sentence starts with a capital`() {
        for line in Self.everyLine {
            #expect(line.first?.isUppercase == true, "\(line)")
        }
    }
}
