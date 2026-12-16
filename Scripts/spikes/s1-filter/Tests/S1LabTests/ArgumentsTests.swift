// SPDX-License-Identifier: Apache-2.0

@testable import S1Lab
import Testing

/// The command line is read strictly, and every number is held to a fixed range.
struct ArgumentsTests {
    @Test(arguments: [
        (["names"], LabCommand.names),
        (["loopback"], .loopback),
        (["rr"], .roundTrips),
        (["burst"], .burst(remote: false, seconds: Burst.defaultSeconds)),
        (["burst", "--remote"], .burst(remote: true, seconds: Burst.defaultSeconds)),
        (["burst", "--seconds", "300"], .burst(remote: false, seconds: 300)),
        (["burst", "--seconds", "5", "--remote"], .burst(remote: true, seconds: 5)),
        (["spawn"], .spawn(count: Spawn.defaultCount)),
        (["spawn", "--count", "1"], .spawn(count: 1)),
        (["spawn", "--count", "500"], .spawn(count: 500)),
        (["nq"], .networkQuality(runs: 5)),
        (["nq", "--runs", "5"], .networkQuality(runs: 5)),
        (["xpc-probe", "--app", "/Applications/Made Up.app"], .xpcProbe(app: "/Applications/Made Up.app")),
        (["spawn-child"], .spawnChild),
    ])
    func `a form the lab knows is read as it is meant`(arguments: [String], command: LabCommand) {
        #expect(Arguments.parse(arguments) == command)
    }

    @Test(arguments: [
        [], ["Names"], ["names", "extra"], ["loopback", "--remote"], ["rr", "1"],
        ["burst", "--seconds"], ["burst", "--seconds", "0"], ["burst", "--seconds", "301"],
        ["burst", "--seconds", "-5"], ["burst", "--seconds", "+5"], ["burst", "--seconds", "1e2"],
        ["burst", "--seconds", "00030"],
        ["burst", "--remote", "--remote"], ["burst", "--seconds", "5", "--seconds", "6"], ["burst", "--host", "x"],
        ["spawn", "--count", "0"], ["spawn", "--count", "501"], ["spawn", "--count"], ["spawn", "7"],
        ["nq", "--runs", "11"], ["nq", "--runs", "0"], ["nq", "--count", "5"], ["nq", "--runs", "5", "--runs", "5"],
        ["xpc-probe"], ["xpc-probe", "--app"], ["xpc-probe", "--app", ""], ["xpc-probe", "/Applications/X.app"],
        ["xpc-probe", "--app", String(repeating: "a", count: 1025)], ["spawn-child", "1"], ["--help"],
    ])
    func `anything else is a usage error`(arguments: [String]) {
        #expect(Arguments.parse(arguments) == nil)
    }

    @Test func `the usage names every subcommand and no destination`() {
        for name in ["names", "loopback", "burst", "rr", "spawn", "nq", "xpc-probe"] {
            #expect(Arguments.usage.contains("s1-lab " + name))
        }
        #expect(!Arguments.usage.contains("example"))
        #expect(!Arguments.usage.contains("spawn-child"))
    }
}
