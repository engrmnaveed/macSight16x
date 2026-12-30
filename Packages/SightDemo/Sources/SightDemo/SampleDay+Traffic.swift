// SPDX-License-Identifier: Apache-2.0

import SightNet

/// A run of connections from one process to one host: `count` of them, spread evenly from `first` to `last`,
/// each `length` seconds long, carrying `sent` and `received` bytes between them. With `staysOpen`, the
/// last one is still open at 10:02. `policy` is what the policy did with each of them, and with
/// `isFirstContact` the run's first connection is the first time Sight saw its actor, or any actor on the
/// Mac, contact the host's service. With `isSampled`, the timeline reads the run as the sampling provider sees
/// it, which counts no bytes, so such a run carries none (`DemoActivity`). `command` gives the run's first
/// connections to a command its process ran.
struct TrafficRow: Equatable {
    let process: SampleProcess
    let service: SampleService
    /// `nil` for a connection made to an address, with no name.
    let host: String?
    let remote: Endpoint
    let first: Int
    var last: Int?
    var count = 1
    let sent: UInt64
    let received: UInt64
    var length = 2
    var staysOpen = false
    var policy = SamplePolicy.passed
    var isFirstContact = false
    var isSampled = false
    var command: Command?

    /// The connections of a run that a command made: the first `count` of them, by the first command of `tool`, the one
    /// the session's frame shows (B8). The rest of the run is its process's own.
    struct Command: Equatable {
        let tool: SampleTool
        var count = 1
    }

    /// The process that made one of the run's connections, by its place in the run.
    func process(at position: Int) -> SampleProcess {
        guard let command, position < command.count else { return process }
        return SampleDay.firstRun(of: command.tool, startedBy: process) ?? process
    }
}

extension SampleDay {
    /// Every sample connection, by actor. The amounts add up to the copy guide's "Actors today" table; the
    /// amounts per service for Claude Code in acme-api are those of the agent session frame (B8).
    ///
    /// The times are set so that the day's 1× timeline gives the guide's rows in the guide's order (M2-11, the lead's
    /// ruling D3): no other connection of Claude Code's to GitHub falls near its 09:31 upload, so the upload has a line
    /// of its own, and nothing falls in the time Sight was not running, 03:25 to 07:41 (`DemoHistory.absence`), which
    /// the timeline reads as a gap in the connection stream. `DemoTrafficTotalsTests` holds every total to what it was
    /// before the times moved.
    ///
    /// A connection's identifier and its local port come from its place here, so a new actor's rows go at the end.
    static var traffic: [TrafficRow] {
        claudeCodeTraffic + storefrontTraffic + codexTraffic + openClawTraffic + appTraffic + macOSTraffic
            + aiderTraffic
    }

    private enum Remote {
        static let anthropic = web(198, 51, 100, 10)
        static let githubWeb = web(198, 51, 100, 21)
        static let githubAPI = web(198, 51, 100, 22)
        static let githubObjects = web(198, 51, 100, 23)
        static let npm = web(104, 16, 3, 35)
        static let pypi = web(198, 51, 100, 31)
        static let pythonHosted = web(198, 51, 100, 32)
        static let acmeStaging = web(198, 51, 100, 40)
        static let postgres = Endpoint(address: .ipv4(127, 0, 0, 1), port: 5432)
        static let telemetry = web(203, 0, 113, 50)
        static let drop = web(203, 0, 113, 77)
        static let gmail = Endpoint(address: .ipv4(198, 51, 100, 60), port: 993)
        static let telegram = web(198, 51, 100, 70)

        static func web(_ first: UInt8, _ second: UInt8, _ third: UInt8, _ fourth: UInt8) -> Endpoint {
            Endpoint(address: .ipv4(first, second, third, fourth), port: 443)
        }
    }

    /// One connection to a sample service the guide does not name.
    private static func sample(
        _ number: Int,
        from process: SampleProcess,
        at time: Int,
        sent: UInt64,
        received: UInt64
    ) -> TrafficRow {
        let (host, remote) = sampleHost(number)
        return TrafficRow(
            process: process, service: .sample(number), host: host, remote: remote, first: time,
            sent: sent, received: received
        )
    }

    /// 14 services, 2 new, 3.4 MB sent, 61 MB received, from 09:12.
    private static let claudeCodeTraffic: [TrafficRow] = [
        // "10:01 Claude Code is talking to Anthropic."
        TrafficRow(
            process: .claudeCode, service: .anthropic, host: "api.anthropic.com", remote: Remote.anthropic,
            first: at(9, 12, 5), last: at(10, 1), count: 118, sent: 940_000, received: 6_200_000, length: 20,
            staysOpen: true
        ),
        // Its work with GitHub, every 4, 7 and 12 minutes: none of it within a minute of the 09:31 upload, so the
        // upload is a line of its own. The first is the git of 09:13's.
        TrafficRow(
            process: .claudeCode, service: .github, host: "github.com", remote: Remote.githubWeb,
            first: at(9, 13), last: at(9, 57), count: 12, sent: 20000, received: 4_000_000,
            command: .init(tool: .git)
        ),
        TrafficRow(
            process: .claudeCode, service: .github, host: "api.github.com", remote: Remote.githubAPI,
            first: at(9, 14), last: at(9, 56), count: 7, sent: 15000, received: 940_000
        ),
        TrafficRow(
            process: .claudeCode, service: .github, host: "objects.githubusercontent.com",
            remote: Remote.githubObjects, first: at(9, 22), last: at(9, 46), count: 3, sent: 5000,
            received: 9_000_000
        ),
        // "09:31 Claude Code sent 2.1 MB to GitHub."
        TrafficRow(
            process: .claudeCode, service: .github, host: "github.com", remote: Remote.githubWeb,
            first: at(9, 31, 18), sent: 2_060_000, received: 60000, length: 8
        ),
        // "09:14 Claude Code downloaded 38 MB from npm.": all of it by the npm of 09:14, which runs for 29 seconds, so
        // the last connection ends as it does.
        TrafficRow(
            process: .claudeCode, service: .npm, host: "registry.npmjs.org", remote: Remote.npm,
            first: at(9, 14), last: at(9, 14, 28), count: 41, sent: 120_000, received: 38_000_000, length: 1,
            command: .init(tool: .npm, count: 41)
        ),
        // The first is the psql of 09:16's.
        TrafficRow(
            process: .claudeCode, service: .postgres, host: nil, remote: Remote.postgres,
            first: at(9, 16), last: at(9, 58), count: 9, sent: 12000, received: 96000, length: 1,
            command: .init(tool: .psql)
        ),
        // The first is the curl of 09:18's.
        TrafficRow(
            process: .claudeCode, service: .acmeStaging, host: "staging.acme-api.example",
            remote: Remote.acmeStaging, first: at(9, 18), last: at(9, 57), count: 12, sent: 180_000,
            received: 520_000, command: .init(tool: .curl)
        ),
        TrafficRow(
            process: .claudeCode, service: .pypi, host: "pypi.org", remote: Remote.pypi,
            first: at(9, 21), last: at(9, 22), count: 3, sent: 10000, received: 100_000
        ),
        TrafficRow(
            process: .claudeCode, service: .pypi, host: "files.pythonhosted.org", remote: Remote.pythonHosted,
            first: at(9, 21, 10), last: at(9, 22, 10), count: 3, sent: 30000, received: 2_000_000
        ),
        // "09:26 New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time."
        TrafficRow(
            process: .npx, service: .telemetry, host: "telemetry.toolchain.example", remote: Remote.telemetry,
            first: at(9, 26, 2), sent: 8000, received: 2000, length: 3, policy: .notedAsNew, isFirstContact: true
        ),
        // "09:40 Held: Claude Code tried to send 1.2 MB to files.drop.example." Sight held it for 24
        // seconds and the person kept it stopped, so nothing was sent.
        TrafficRow(
            process: .curl, service: .notRecognized, host: "files.drop.example", remote: Remote.drop,
            first: at(9, 40, 7), sent: 0, received: 0, length: 24,
            policy: .heldThenKeptStopped(attempted: 1_200_000), isFirstContact: true
        ),
    ] + (1 ... 6).map { sample($0, from: .claudeCode, at: at(9, 30 + $0), sent: 2000, received: 6000) }

    /// What is done in storefront-web, from 08:47, by Claude Code's session there and by Cursor, the app it runs
    /// inside: 52 connections to 6 services, 1.1 MB sent, 18 MB received. The session made 43 of them, to 5 services,
    /// with 810 KB sent and 8.5 MB received; Cursor the other nine, to GitHub, with 300 KB sent and 9.5 MB received.
    /// The frames draw all 52 as Cursor's. They stand in one order, so that each has the identifier and the port it
    /// had.
    private static let storefrontTraffic: [TrafficRow] = [
        TrafficRow(
            process: .claudeCodeInCursor, service: .anthropic, host: "api.anthropic.com", remote: Remote.anthropic,
            first: at(8, 48), last: at(10, 0), count: 30, sent: 600_000, received: 5_000_000, length: 20,
            staysOpen: true
        ),
        TrafficRow(
            process: .cursor, service: .github, host: "github.com", remote: Remote.githubWeb,
            first: at(8, 50), last: at(9, 50), count: 8, sent: 280_000, received: 5_400_000
        ),
        // "09:58 Cursor received 4.1 MB from GitHub."
        TrafficRow(
            process: .cursor, service: .github, host: "github.com", remote: Remote.githubWeb,
            first: at(9, 58), sent: 20000, received: 4_100_000, length: 6
        ),
        TrafficRow(
            process: .claudeCodeInCursor, service: .npm, host: "registry.npmjs.org", remote: Remote.npm,
            first: at(8, 52), last: at(8, 53), count: 10, sent: 150_000, received: 3_200_000, length: 1
        ),
    ] + (1 ... 3).map { sample($0, from: .claudeCodeInCursor, at: at(9, 5 * $0), sent: 20000, received: 100_000) }

    /// 4 services, 210 KB sent, 2.3 MB received, from 08:05. Its last connection ends at 09:40.
    private static let codexTraffic: [TrafficRow] = [
        TrafficRow(
            process: .codex, service: .github, host: "github.com", remote: Remote.githubWeb,
            first: at(8, 6), last: at(9, 39, 40), count: 6, sent: 150_000, received: 2_000_000, length: 20
        ),
    ] + (1 ... 3).map { sample($0, from: .codex, at: at(8, 10 * $0), sent: 20000, received: 100_000) }

    /// 9 services, 640 KB sent, 4.8 MB received. Its night's other work, with seven sample services, comes every 25
    /// minutes from 00:25, before its 03:10 check and the Mac's sleep.
    private static let openClawTraffic: [TrafficRow] = [
        // "03:10 OpenClaw talked to Gmail and Telegram." The sampling provider saw these three connections and counted
        // no bytes, so the line names no amount and the two services share it (the lead's ruling D4 on M2-11). What
        // they carried is counted on OpenClaw's later connections to the same services, so the day's totals hold.
        TrafficRow(
            process: .openClaw, service: .gmail, host: "imap.gmail.com", remote: Remote.gmail,
            first: at(3, 10), sent: 0, received: 0, length: 60, isSampled: true
        ),
        TrafficRow(
            process: .openClaw, service: .telegram, host: "api.telegram.org", remote: Remote.telegram,
            first: at(3, 10, 20), last: at(3, 10, 40), count: 2, sent: 0, received: 0, length: 5, isSampled: true
        ),
        TrafficRow(
            process: .openClaw, service: .gmail, host: "imap.gmail.com", remote: Remote.gmail,
            first: at(7, 50), last: at(9, 10), count: 3, sent: 200_000, received: 3_000_000, length: 5
        ),
        TrafficRow(
            process: .openClaw, service: .telegram, host: "api.telegram.org", remote: Remote.telegram,
            first: at(9, 30), sent: 300_000, received: 1_100_000, length: 20, staysOpen: true
        ),
    ] + (1 ... 7).map { sample($0, from: .openClaw, at: at(0, 25 * $0), sent: 20000, received: 100_000) }

    /// Safari, Slack, Mail, Spotify and Xcode together: 5.2 MB sent, 240 MB received, and 9 services, which are the
    /// other four's: Safari's are not kept, and its rows say where it went as the provider reports it.
    private static let appTraffic: [TrafficRow] = (1 ... 8).map {
        sample($0, from: .safari, at: at(8, 10 + 10 * $0), sent: 250_000, received: 11_250_000)
    } + [
        sample(9, from: .slack, at: at(8, 5), sent: 750_000, received: 15_000_000),
        sample(10, from: .slack, at: at(9, 5), sent: 750_000, received: 15_000_000),
        TrafficRow(
            process: .mail, service: .gmail, host: "imap.gmail.com", remote: Remote.gmail,
            first: at(8, 2), last: at(9, 2), count: 2, sent: 500_000, received: 10_000_000, length: 5
        ),
        sample(11, from: .mail, at: at(8, 30), sent: 500_000, received: 10_000_000),
        sample(12, from: .spotify, at: at(8, 15), sent: 100_000, received: 40_000_000),
        sample(13, from: .spotify, at: at(9, 15), sent: 100_000, received: 40_000_000),
        sample(14, from: .xcode, at: at(8, 41), sent: 200_000, received: 8_000_000),
        sample(15, from: .xcode, at: at(8, 42), sent: 150_000, received: 6_000_000),
        sample(16, from: .xcode, at: at(8, 43), sent: 150_000, received: 6_000_000),
    ]

    /// 12 services, 1.4 MB sent, 33 MB received: every 45 minutes from 00:30 until the Mac slept, and every 15
    /// minutes from 07:45, once it woke.
    private static let macOSTraffic: [TrafficRow] = (1 ... 12).map { number in
        let time = number <= 4 ? at(0, 30 + 45 * (number - 1)) : at(7, 45 + 15 * (number - 5))
        return sample(number, from: .macOS, at: time, sent: 116_000, received: 2_750_000)
    }

    /// 1 service, 45 KB sent, 240 KB received: three connections at 08:34, 08:36 and 08:38. aider has run since the day
    /// before, so Anthropic is not new for it, and it has no scope, as an app has none.
    private static let aiderTraffic: [TrafficRow] = [
        TrafficRow(
            process: .aider, service: .anthropic, host: "api.anthropic.com", remote: Remote.anthropic,
            first: at(8, 34), last: at(8, 38), count: 3, sent: 45000, received: 240_000, length: 20
        ),
    ]
}
