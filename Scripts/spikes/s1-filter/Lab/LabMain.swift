// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared

/// The spike's lab tool, `s1-lab`: it makes known traffic on the test Mac, so that the filter's numbers can be read
/// against it, and prints one `LabReport` as JSON. Throwaway spike code, run only on the test Mac.
///
/// Exit status: 0 when the subcommand ran to its end, 1 when it could not start, 2 for a usage error.
@main
enum LabMain {
    static func main() async {
        guard let command = Arguments.parse(Array(CommandLine.arguments.dropFirst())) else {
            FileHandle.standardError.write(Data((Arguments.usage + "\n").utf8))
            exit(2)
        }
        if command == .spawnChild {
            exit(Spawn.child(port: LabFixed.port) ? 0 : 1)
        }
        let report = await Lab.run(command, clock: SystemClock())
        guard let json = Lab.json(report) else {
            exit(1)
        }
        FileHandle.standardOutput.write(json)
        exit(report.outcome == .completed ? 0 : 1)
    }
}

/// Runs one subcommand and makes its report.
enum Lab {
    static func run(_ command: LabCommand, clock: some LabClock) async -> LabReport {
        var report = LabReport(
            command: name(of: command), outcome: .setupFailed, started: .now(), ended: .now(), system: .current()
        )
        switch command {
        case .names:
            report.names = await Names.run()
        case .loopback:
            report.loopback = await Loopback.run(port: LabFixed.port)
        case let .burst(remote, seconds):
            report.burst = await burst(Burst.Plan.make(remote: remote, seconds: seconds), clock: clock)
        case let .hold(remote, seconds):
            report.hold = remote
                ? await RemoteHold.run(seconds: seconds)
                : await Hold.run(.make(remote: false, seconds: seconds), port: LabFixed.port)
        case .roundTrips:
            report.roundTrips = await RoundTrips.run(port: LabFixed.port)
        case let .spawn(count):
            report.spawn = await spawn(count)
        case let .networkQuality(runs):
            report.networkQuality = await onThread { NetworkQuality.run(runs: runs, runner: NetworkQualityRunner()) }
        case let .xpcProbe(app):
            let probe = await XPCProbe.run(app: URL(fileURLWithPath: app))
            report.xpcProbe = probe
            report.outcome = probe.outcome == .extensionNotFound || probe.outcome == .serviceNameNotFound
                ? .setupFailed : .completed
        case .spawnChild:
            break
        }
        if report.names != nil || report.loopback != nil || report.burst != nil || report.roundTrips != nil
            || report.spawn != nil || report.networkQuality != nil || report.hold != nil
        {
            report.outcome = .completed
        }
        report.ended = .now()
        return report
    }

    /// Starts copies of the lab itself; nil when it does not know its own path.
    static func spawn(_ count: Int) async -> SpawnRecord? {
        guard let runner = SelfRunner.current() else {
            return nil
        }
        return await Spawn.run(count: count, port: LabFixed.port, runner: runner)
    }

    /// A burst on the loopback interface runs the lab's own server beside it; a remote one needs none.
    static func burst(_ plan: Burst.Plan, clock: some LabClock) async -> BurstRecord? {
        guard plan.target == .loopback else {
            return await onThread { Burst.run(
                plan,
                connector: NetworkConnector.remote(LabFixed.systemResolverName),
                clock: clock
            ) }
        }
        guard let server = AcceptingServer(port: LabFixed.port) else {
            return nil
        }
        let bound = uptimeNanoseconds() + UInt64(plan.seconds + 5) * Nanoseconds.second + plan.timeoutNs
        async let accepted = onThread { server.serve(untilNs: bound) }
        var record = await onThread { Burst.run(
            plan,
            connector: NetworkConnector.loopback(port: server.port),
            clock: clock
        ) }
        server.stop()
        record.accepted = await accepted
        return record
    }

    static func name(of command: LabCommand) -> LabCommandName {
        switch command {
        case .names: .names
        case .loopback: .loopback
        case .burst: .burst
        case .roundTrips: .roundTrips
        case .spawn, .spawnChild: .spawn
        case .networkQuality: .networkQuality
        case .xpcProbe: .xpcProbe
        case .hold: .hold
        }
    }

    /// The report as one line of JSON with its keys sorted, and a line feed.
    static func json(_ report: LabReport) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(report) + Data("\n".utf8)
    }
}
