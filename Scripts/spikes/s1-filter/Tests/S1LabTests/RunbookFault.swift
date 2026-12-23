// SPDX-License-Identifier: Apache-2.0

import Testing

/// One fault put into session 3's text, and the words by which the runbook's rules must notice it.
struct RunbookFault: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var old: String
    var new: String
    var noticed: String

    init(_ testDescription: String, _ old: String, _ new: String, _ noticed: String) {
        self.testDescription = testDescription
        self.old = old
        self.new = new
        self.noticed = noticed
    }

    /// Faults in who does what, and in what the text names.
    static let shape = [
        RunbookFault(
            "an agent's step with sudo", "1. **Mode off**, **Save report**, **Disable",
            "1. `sudo true`, **Save report**, **Disable", "sudo stands outside"
        ),
        RunbookFault(
            "an agent's step in System Settings", "**The agent**, last, whatever",
            "**The agent**, last, in System Settings → Network, whatever", "System Settings → stands outside"
        ),
        RunbookFault(
            "a command of the agent's that nobody listed", "(`fdesetup status` only reads)", "(`fdesetup disable`)",
            "not on the list of what the agent runs"
        ),
        RunbookFault(
            "a program of the agent's, by its path", "2. Saves `numbers.sh`,",
            "2. Runs `/Applications/Other.app/Contents/MacOS/Other`, saves `numbers.sh`,",
            "not on the list of what the agent runs"
        ),
        RunbookFault(
            "a block of code in an agent's part", "2. Saves `numbers.sh`,", "```\ntrue\n```\n\n2. Saves `numbers.sh`,",
            "a block of code stands in an agent's part"
        ),
        RunbookFault(
            "a block of code in nobody's part", "### Every wait has an end\n",
            "### Every wait has an end\n\n```\ntrue\n```\n", "a block of code nobody agreed on"
        ),
        RunbookFault(
            "the check of the number in an agent's part", "2. Saves `numbers.sh`,",
            "2. Types ps -ww -p <number>, saves `numbers.sh`,", " ps - stands outside"
        ),
        RunbookFault(
            "a password typed by the agent", "2. Saves `numbers.sh`,",
            "2. Types the password when macOS asks, saves `numbers.sh`,", "speaks of a password"
        ),
        RunbookFault(
            "a second command after one of the lab's", "lab-base-hold-remote.json`. `lived",
            "lab-base-hold-remote.json; true`. `lived", "more than a file's name follows"
        ),
        RunbookFault(
            "a line of numbers.sh that does more than read", "rows()      { snapshot '.labFlows | length'; }",
            "rows()      { snapshot '.labFlows | length'; true; }", "does more than read"
        ),
        RunbookFault(
            "a step of the owner's with no paragraph", "**Yours:** stop the filter for 20", "Stop the filter for 20",
            "3.7: its title and its **Yours:** part"
        ),
        RunbookFault(
            "a paragraph with no reason", "Why yours: the login is your password, and",
            "The login is your password, and", "does not say why"
        ),
        RunbookFault(
            "a paragraph with nothing that waits", "Waiting on it: the end of the session.", "", "does not say why"
        ),
        RunbookFault(
            "a bare command", "**Yours:** stop the filter for 20 seconds with one line, which",
            "**Yours:** `sudo sh`, which", "does not start with what it is"
        ),
        RunbookFault(
            "a title that names nobody", "(yours, with the agent)\n\n**The agent**, before it",
            "\n\n**The agent**, before it", "3.7 does not say who"
        ),
        RunbookFault(
            "a step left out", "### 3.5 Safari and Chrome", "### Safari and Chrome", "the steps are not"
        ),
        RunbookFault(
            "a way to a step that is not there", "go to 3.9 |\n| not `200`", "go to 3.12 |\n| not `200`",
            "3.12 is named"
        ),
        RunbookFault(
            "minutes that do not add up", "still shows the filter) | 6 |", "still shows the filter) | 16 |",
            "minutes do not come"
        ),
        RunbookFault(
            "a step of the owner's that the table forgets", "| 3.7 | Stop the filter", "| | Stop the filter",
            "is not the list of them"
        ),
        RunbookFault(
            "a command the lab does not take", "$LAB nq --runs 5 > $OUT/lab-nq-statisticsLow",
            "$LAB nq --run 5 > $OUT/lab-nq-statisticsLow", "the lab does not take: nq --run 5"
        ),
        RunbookFault(
            "a run that is too long", "$LAB hold --seconds 300", "$LAB hold --seconds 400",
            "the lab does not take: hold --seconds 400"
        ),
        RunbookFault(
            "two runs with one report", "$OUT/lab-crash2-hold-remote.json", "$OUT/lab-crash1-hold-remote.json",
            "no report of its own"
        ),
        RunbookFault(
            "two runs on one port", "$LAB hold --remote --seconds 90 > $OUT/lab-crash1",
            "$LAB hold --seconds 90 > $OUT/lab-crash1", "the lab's port run together"
        ),
        RunbookFault(
            "a mode that is not there", "| 3.3c | `statisticsMedium` |", "| 3.3c | `statisticsMiddle` |",
            "no such name: statisticsMiddle"
        ),
        RunbookFault(
            "an event that is not there", "`filterStatus`", "`filterState`", "no such name: filterState"
        ),
        RunbookFault(
            "a key no report has", "'.extensionPID'", "'.extensionPid'", "no such key: extensionPid"
        ),
        RunbookFault(
            "an answer the build does not give", "\"The host's signature verifies\"",
            "\"The host's signature is right\"", "the build has no answer"
        ),
    ]
}
