// SPDX-License-Identifier: Apache-2.0

extension RunbookFault {
    /// Faults in what keeps the session safe.
    static let safety = [
        RunbookFault(
            "a hang that is never continued", " -CONT <number>'` and do not press", "'` and do not press",
            "does not let it go on by itself"
        ),
        RunbookFault(
            "a hang that is stopped twice", " -CONT <number>'` and do not press", " -STOP <number>'` and do not press",
            "does not let it go on by itself"
        ),
        RunbookFault(
            "a hang of 200 seconds", " 20; ", " 200; ", "does not let it go on by itself"
        ),
        RunbookFault(
            "a second line that stops the filter", "6. Last: `sudo -k`",
            "6. `sudo true -STOP <number>`, then `sudo -k`", "or is not the only one"
        ),
        RunbookFault(
            "a line with sudo that nobody agreed on", "6. Last: `sudo -k`", "6. `sudo true`, then `sudo -k`",
            "a line with sudo is not one of those agreed on"
        ),
        RunbookFault(
            "a crash that asks first", " -KILL <number>` and", " -TERM <number>` and",
            "the line that crashes the filter is not the one agreed on"
        ),
        RunbookFault(
            "no way back from the hang", "open another Terminal window and type `", "wait. `",
            "the way back from the hang is not there"
        ),
        RunbookFault(
            "no way back from a crash", "6. If the agent has not written five minutes after you pressed Return, open a",
            "6. Later, open a", "3.6 no longer says: 6. If"
        ),
        RunbookFault(
            "no way back after the hang", "5. A minute after the prompt is back, open a web page.", "5. Go on.",
            "3.7 no longer says: 5. A minute"
        ),
        RunbookFault(
            "a path cut to the window's width", "`ps -ww -p <number>", "`ps -p <number>", "3.6 no longer says: `ps -ww"
        ),
        RunbookFault(
            "a check of the number that never ends", "a new number, once.", "a new number.",
            "3.6 no longer says: gives you"
        ),
        RunbookFault(
            "the app moved with the filter still on", "**Only if `filteron` printed `0` and `net` printed `200`:** in",
            "In", "3.9 no longer says: 3. **Only if"
        ),
        RunbookFault(
            "filteron by what the host asked for", ".kind == \"filterStatus\"", ".kind == \"filterDisableSaved\"",
            "The numbers that decide no longer says: \nfilteron()"
        ),
        RunbookFault(
            "filteron the wrong way round", "| .code * .detail'", "| 1 - .code * .detail'",
            "The numbers that decide no longer says: \nfilteron()"
        ),
        RunbookFault(
            "the host not opened again", "Then quits the host and opens it again, which makes it ask the system anew",
            "Then waits", "3.9 no longer says: Then quits the host"
        ),
        RunbookFault(
            "no second restart", "| Restart once more, log in, and look again.", "| It is gone.",
            "3.9 no longer says: | Every such line"
        ),
        RunbookFault(
            "no end for another state", ", or one in any other state |", " |", "3.9 no longer says: | A line that"
        ),
        RunbookFault(
            "the host decides", "**The list says whether the filter is gone, never the host:**",
            "**The host says whether the filter is gone, never the list:**", "3.9 no longer says: **The list"
        ),
        RunbookFault(
            "a number that says faulty is gone", "- The first number of `actions`, read after every snapshot, is",
            "- `actions` is read, and is sometimes", "The numbers that decide no longer says"
        ),
        RunbookFault(
            "the yes covers the drills", "The yes does not cover the crashes and the hang",
            "The yes covers the crashes and the hang", "3.1 no longer says"
        ),
        RunbookFault(
            "the build's log is reported back", "not the name of its log, and never the log.", "and its log.",
            "3.0 no longer says"
        ),
        RunbookFault(
            "the browsers' signers are no longer optional", "signer (yours, optional)", "signer (yours)",
            "3.10 is no longer optional"
        ),
        RunbookFault(
            "a wait with no row", "| **Activate** (`activationCompleted`) | 2 minutes, counted", "| | counted",
            "the waits and their bounds are not"
        ),
        RunbookFault(
            "a longer bound", "(`filterDisableSaved`) | 30 seconds |", "(`filterDisableSaved`) | 30 minutes |",
            "the waits and their bounds are not"
        ),
        RunbookFault(
            "the whole table of waits gone", "### Every wait has an end", "### Waits",
            "the bounds of the waits are gone"
        ),
        RunbookFault(
            "a wait that sends nowhere", "Press it once more. Still none: write `no`, go to 3.9 |",
            "Press it once more, then go where the step says |", "a wait has no step to go to"
        ),
        RunbookFault(
            "a place where a snapshot may not come and nothing follows", "| 3.8 | Writes `other`, goes to 3.9 |\n", "",
            "not every place says what follows"
        ),
    ]
}
