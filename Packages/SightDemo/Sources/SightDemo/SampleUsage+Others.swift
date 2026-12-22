// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// The apps and tools below Slack, 33 of them, as the frames have it: "33 more apps".
///
/// Safari, Mail, Spotify, Terminal, Codex, OpenClaw, Postgres and aider are the sample day's own (`SampleDay`), with
/// figures that make the disk panel's frame: Safari reads and writes 3.8 MB/s. Twenty-five more apps, one process each,
/// share what the rest of the sample's totals leave. Tools outside any app are groups of their own.
extension SampleUsage {
    /// The CPU of these is written as cores, not shares of the Mac: they use 0.08 of the 2.76 cores the Mac's 23% comes
    /// to, less than any of the table's five, and Slack's 0.12 is the most one of them may have.
    private static let written: [SampleApp] = [
        SampleApp("Safari", in: "/Applications/Safari.app", [
            SampleUse(902, "Safari", "Contents/MacOS/Safari", [0.0060, 120_000_000, 1_200_000, 200_000, 0.08]),
            SampleUse(903, "Safari Networking", "Contents/MacOS/com.apple.WebKit.Networking", [
                0.0030, 40_000_000, 500_000, 100_000, 0.04,
            ]),
            SampleUse(904, "Safari Web Content", Self.webContent, [0.0050, 110_000_000, 700_000, 200_000, 0.07]),
            SampleUse(905, "Safari Web Content", Self.webContent, [0.0030, 70_000_000, 400_000, 100_000, 0.04]),
            SampleUse(906, "Safari Web Content", Self.webContent, [0.0020, 40_000_000, 200_000, 100_000, 0.02]),
            SampleUse(907, "Safari Graphics and Media", "Contents/MacOS/com.apple.WebKit.GPU", [
                0.0010, 20_000_000, 0, 100_000, 0.00,
            ]),
        ]),
        SampleApp("Mail", in: "/Applications/Mail.app", [
            SampleUse(921, "Mail", "Contents/MacOS/Mail", [0.0030, 130_000_000, 30000, 10000, 0.02]),
            SampleUse(922, "MailHelper", "Contents/XPCServices/MailHelper.xpc/Contents/MacOS/MailHelper", [
                0.0010, 40_000_000, 20000, 10000, 0.01,
            ]),
        ]),
        SampleApp("Spotify", in: "/Applications/Spotify.app", [
            SampleUse(930, "Spotify", "Contents/MacOS/Spotify", [0.0090, 60_000_000, 20000, 10000, 0.08]),
            SampleUse(931, "Spotify Helper (Renderer)", Self.spotifyHelper, [0.0050, 50_000_000, 10000, 0, 0.06]),
            SampleUse(932, "Spotify Helper (GPU)", Self.spotifyHelper, [0.0020, 20_000_000, 10000, 0, 0.03]),
            SampleUse(933, "Spotify Helper", Self.spotifyHelper, [0.0010, 10_000_000, 5000, 5000, 0.02]),
            SampleUse(934, "Spotify Helper", Self.spotifyHelper, [0.0010, 10_000_000, 5000, 5000, 0.01]),
        ]),
        SampleApp("Terminal", in: "/System/Applications/Utilities/Terminal.app", [
            SampleUse(611, "Terminal", "Contents/MacOS/Terminal", [0.0030, 60_000_000, 10000, 10000, 0.02]),
        ]),
        SampleApp(lone: SampleUse(45120, "codex", "/usr/local/bin/codex", [0.0002, 120_000_000, 0, 0, 0.01])),
        SampleApp(lone: SampleUse(
            812,
            "OpenClaw",
            "/usr/local/bin/openclaw",
            [0.0060, 90_000_000, 10000, 10000, 0.05]
        )),
        SampleApp(lone: SampleUse(6120, "postgres", "/usr/local/bin/postgres", [0.0020, 60_000_000, 5000, 5000, 0.02])),
        SampleApp(lone: SampleUse(38104, "aider", "/usr/local/bin/aider", [0.0004, 90_000_000, 0, 0, 0.01])),
    ]

    private static let webContent = "Contents/MacOS/com.apple.WebKit.WebContent"
    private static let spotifyHelper = "Contents/Frameworks/Spotify Helper.app/Contents/MacOS/Spotify Helper"

    /// The apps that fill the rest of the 33, one process each.
    private static let fillers = [
        "Notes", "Calendar", "Preview", "Messages", "Photos", "Maps", "Reminders", "Contacts", "FaceTime", "TextEdit",
        "Calculator", "Books", "News", "Stocks", "Weather", "Home", "Voice Memos", "Podcasts", "Music", "Shortcuts",
        "Freeform", "Clock", "Zoom", "Raycast", "Loom",
    ]

    static let others: [SampleApp] = {
        let named = written.map { row in
            SampleApp(
                name: row.name,
                bundle: row.bundle,
                processes: row.processes.map { $0.withShare($0.share / cores) }
            )
        }
        // What the totals leave goes equally to the fillers: of CPU, of memory (the guide's 9.8 GB of app memory less
        // the rest of the rows), and of power.
        let used = named.flatMap(\.processes)
        let share = parts(0.08 / cores - used.reduce(0) { $0 + $1.share }, fillers.count)
        let memory = wholeParts(appMemory - topFiveMemory - used.reduce(0) { $0 + $1.memory }, fillers.count)
        let power = parts(1.60 - used.reduce(0) { $0 + $1.power }, fillers.count)
        let apps = fillers.enumerated().map { index, name in
            SampleApp(name, in: "/Applications/\(name).app", [
                SampleUse(
                    Int32(2000 + index),
                    name,
                    "Contents/MacOS/\(name)",
                    [share[index], memory[index], 1000, 1000, power[index]]
                ),
            ])
        }
        return named + apps
    }()
}
