// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What keeps session 3 safe, held word for word: the owner's lines in the two drills, the ways back, the numbers that
/// stop the session, the bound of every wait, and the ends of the removal. A change to one of these fails here until
/// this file says the same, so that nobody makes it in passing.
extension Runbook {
    /// Words that must stand in a section, in the part named.
    struct Held {
        /// The step's number, or the title of a section that is not a step.
        var place: String
        var part: Part
        var words: String
    }

    static let held = [
        // What the owner's one yes covers, and what stops the session.
        Held(place: "Who does what", part: .neither, words: "The yes does not cover it. The agent stops,"),
        Held(place: "3.1", part: .yours, words: """
        The yes does not cover the crashes and the hang (you type those yourself, at the time) or the escape ladder.
        """),
        Held(place: "The numbers that decide", part: .neither, words: "The agent then stops, and the ladder is yours:"),
        Held(
            place: "The numbers that decide", part: .neither,
            words: "- `net` does not print `200`, twice, 30 seconds apart, while the filter is on. If a mode is set,"
        ),
        Held(
            place: "The numbers that decide", part: .neither,
            words: "- The first number of `actions`, read after every snapshot, is larger than the second:"
        ),
        // What leaves either Mac.
        Held(place: "3.0", part: .yours, words: "not the name of its log, and never the log."),
        Held(place: "What leaves that Mac", part: .neither, words: "Only the folder `~/S1-results/session-3/out`:"),
        Held(place: "What leaves that Mac", part: .neither, words: "a program of yours, and no log."),
        // The drills: the check of the number, and the ways back. A web page that fails is told in two pieces here and
        // below, since the word between them is one that a test may not hold.
        Held(place: "3.6", part: .yours, words: """
        `ps -ww -p <number> -o comm=`. It prints one path, which must end in `com.16xbrains.sight.filter`
        """),
        Held(
            place: "3.6", part: .yours,
            words: "gives you a new number, once. If that one fails too, there is no crash: the agent writes `stopped`"
        ),
        Held(place: "3.6", part: .yours, words: """
        6. If the agent has not written five minutes after you pressed Return, open a web page. If it does not
        """),
        Held(place: "3.6", part: .yours, words: ", the ladder, from rung 1."),
        Held(place: "3.6", part: .agent, words: "| not `200`, twice | any | The filter is faulty | Stop: the ladder"),
        Held(place: "3.7", part: .yours, words: "2 of step 3.6 again with the new number, with the same end"),
        Held(place: "3.7", part: .yours, words: "**Then leave that window alone:** no Ctrl-C, and do not close it."),
        Held(place: "3.7", part: .yours, words: """
        4. If the prompt is not back after 40 seconds, or the window was closed: open another Terminal window and type `
        """),
        Held(place: "3.7", part: .yours, words: "5. A minute after the prompt is back, open a web page. If it"),
        Held(place: "3.7", part: .yours, words: ", the ladder, from rung 1."),
        Held(place: "3.8", part: .yours, words: "2. Open a web page. If it does not"),
        Held(place: "3.8", part: .yours, words: "within a minute, the ladder, from rung 1."),
        // The removal: never with the filter still on, by the list and not by the host, and always with an end. The app
        // goes to the Trash on the word of `filteron`, so the line that reads it is held, and the host opened again
        // before it, which makes the word a new one.
        Held(place: "The numbers that decide", part: .neither, words: #"""

        filteron()  { jq '[.events[] | select(.kind == "filterStatus" or .kind == "filterConfigurationChanged")][-1] \#
        | .code * .detail' "$(newest)"; }

        """#),
        Held(place: "3.9", part: .agent, words: """
        Then quits the host and opens it again, which makes it ask the system anew (`filterStatus`), and presses \
        **Save report**. Two numbers must be right before the app is touched: `filteron` prints `0`, and `net` prints \
        `200`.
        """),
        Held(place: "3.9", part: .agent, words: """
        3. **Only if `filteron` printed `0` and `net` printed `200`:** in Finder, moves `/Applications/16x Sight.app`
        """),
        Held(place: "3.9", part: .agent, words: "`filteron` prints `1` or nothing, or `net` anything but `200` twice"),
        Held(place: "3.9", part: .agent, words: "**the app stays where it is:**"),
        Held(place: "3.9", part: .yours, words: "**The list says whether the filter is gone, never the host:**"),
        Held(place: "3.9", part: .yours, words: "and log in. Open a web page. If it does not"),
        Held(place: "3.9", part: .yours, words: "within a minute, the ladder, from rung 2:"),
        Held(place: "3.9", part: .yours, words: "| No such line | `gone`. Go to 3 below |"),
        Held(place: "3.9", part: .yours, words: """
        | Every such line reads "terminated waiting to uninstall on reboot" | Restart once more, log in, and look again.
        """),
        Held(place: "3.9", part: .yours, words: """
        | A line that is still there after that second restart, or one in any other state | Stop: \
        the ladder, from rung 3
        """),
        Held(place: "3.9", part: .yours, words: "that is the end of the removal in this session."),
    ]

    /// Every wait of the session, in order, with how long it may last.
    static let waits = [
        "`hold --seconds N` | N + 75 seconds",
        "`burst --seconds N` | N + 10 seconds",
        "`rr`; `nq --runs 5`; `loopback` | 7, 8 and 11 minutes",
        "Three pages in a browser | 5 minutes",
        "**Take snapshot** (`snapshotReceived`) | 15 seconds, or until `snapshotFailed`",
        "The second snapshot (`followUpSnapshotReceived`) | 25 seconds after the first",
        "**Set mode** (`modeSet`), **Reset counters** (`countersReset`) | 30 seconds, or until the event of a failure",
        "**Mode off** (`modeSet`) | 30 seconds",
        "**Enable filter** (`filterEnableSaved`) | 30 seconds, counted again from your answer if macOS asks",
        "**Activate** (`activationCompleted`) | 2 minutes, counted again from your answer if macOS asks",
        "**Deactivate** (`deactivationCompleted`) | 2 minutes; in session 1 it took about 50 seconds",
        "**Disable filter** (`filterDisableSaved`) | 30 seconds",
        "The host, opened again in 3.9 (`filterStatus`) | 30 seconds, or until `filterLoadFailed`",
        "**Save report** (`reportSaved`) | 30 seconds",
        "You | No limit",
        "A restart, up to the login window and after the login | 5 minutes each",
    ]
    /// Where a snapshot is waited for, so where the text must say what follows when none comes.
    static let snapshots = [
        "3.2", "3.3, 3.4 and 3.5", "3.6 and 3.7, before a line of yours", "3.6 and 3.7, after it", "3.8",
    ]

    private func section(_ place: String) -> Section? {
        sections.first { $0.step == place || $0.title == place }
    }

    /// The words of `held` stand where they must, and step 3.10 stays the owner's to leave out.
    func heldProblems() -> [String] {
        let gone = Self.held.filter { section($0.place)?.text($0.part).contains($0.words) != true }
        return gone.map { "\($0.place) no longer says: \($0.words)" }
            + (section("3.10")?.who == "yours, optional" ? [] : ["3.10 is no longer optional"])
    }

    /// The owner's lines in the drills, held whole. The line that stops the filter lets it go on again by itself, after
    /// 20 seconds, and nothing else in the session stops it; the way back is the same command; and no other line with
    /// `sudo` stands anywhere. The name of the command that crashes, stops and continues is one a test may not hold, so
    /// it is held by its length and by being the same in every line.
    func drillProblems() -> [String] {
        let crash = section("3.6")?.text(.yours) ?? ""
        let hang = section("3.7")?.text(.yours) ?? ""
        let ends = crash.matches(of: /Type `sudo ([a-z]{4}) -KILL <number>` and \*\*do not press Return yet\*\*/)
        let stops = hang.matches(
            of: /Type `sudo sh -c '([a-z]{4}) -STOP <number>; sleep 20; ([a-z]{4}) -CONT <number>'` and do not press/
        )
        let backs = hang.matches(of: /another Terminal window and type `sudo ([a-z]{4}) -CONT <number>`/)
        var found: [String] = []
        if ends.count != 1 || text.components(separatedBy: "KILL").count != 2 {
            found.append("the line that crashes the filter is not the one agreed on, or not the only one")
        }
        if stops.count != 1 || text.components(separatedBy: "STOP").count != 2 {
            found.append("the line that stops the filter does not let it go on by itself, or is not the only one")
        }
        if backs.count != 1 {
            found.append("the way back from the hang is not there")
        }
        let names = ends.map(\.output.1) + stops.flatMap { [$0.output.1, $0.output.2] } + backs.map(\.output.1)
        if Set(names).count > 1 {
            found.append("the drills' lines do not name one command")
        }
        let lines = text.matches(of: /`(sudo [^`]*)`/).map { String($0.output.1) }
        let others = lines.filter { !["sudo -v", "sudo -k"].contains($0) }
        if others.count != ends.count + stops.count + backs.count {
            found.append("a line with sudo is not one of those agreed on: \(others)")
        }
        return found
    }

    /// `numbers.sh` only reads: each of its lines names a folder, or is a function of one command out of four. Beside
    /// it the session has one block of code, the owner's in 3.0.
    func blockProblems() -> [String] {
        let block = section("The numbers that decide")?.text(.neither).components(separatedBy: "\n```\n") ?? []
        let owners = section("3.0")?.text(.yours).components(separatedBy: "\n```") ?? []
        guard block.count == 3, owners.count == 3, text.components(separatedBy: "```").count == 5 else {
            return ["the session has a block of code nobody agreed on, or lacks one of its two"]
        }
        let line = /(?:OUT|LAB)=~\/[A-Za-z0-9\/-]+|[a-z]+\(\) +\{ (?:jq|snapshot|ls -t|curl -sS) [^;&]+; \}/
        return block[1].components(separatedBy: "\n").filter { $0.wholeMatch(of: line) == nil }
            .map { "a line of `numbers.sh` does more than read: \($0)" }
    }

    /// Every wait has its bound and says what follows, and so does every place where a snapshot may not come.
    func waitProblems() -> [String] {
        guard let lines = section("Every wait has an end")?.lines.map(\.text) else {
            return ["the bounds of the waits are gone"]
        }
        let rows = lines.compactMap { $0.wholeMatch(of: /\| (.+?) \| (.+?) \| (.+) \|/)?.output }
        let waits = rows.map { "\($0.1) | \($0.2)" }.filter { $0 != "What is waited for | How long at most" }
        let places = lines.compactMap { $0.wholeMatch(of: /\| ([^|]+) \| ([^|]+) \|/)?.output }
            .map { String($0.1) }.filter { $0 != "Where" }
        var found = rows.filter { $0.3.contains("the step says") }.map { "a wait has no step to go to: \($0.1)" }
        if waits != Self.waits {
            found.append("the waits and their bounds are not the ones agreed on: \(waits)")
        }
        if places != Self.snapshots {
            found.append("where no snapshot comes, not every place says what follows: \(places)")
        }
        return found
    }
}
