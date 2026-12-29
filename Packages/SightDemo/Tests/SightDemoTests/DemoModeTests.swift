// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightDemo
import SightNet
import Testing

struct DemoModeTests {
    @Test(arguments: [
        (["/Applications/16x Sight.app/Contents/MacOS/16x Sight", "--demo"], true),
        (["16x Sight", "-NSDocumentRevisionsDebugMode", "YES", "--demo"], true),
        (["16x Sight"], false),
        (["16x Sight", "--demo-mode"], false),
        (["--demo"], false),
        ([], false),
    ])
    func `demo mode is asked for with one launch argument`(arguments: [String], expected: Bool) {
        #expect(DemoMode.isRequested(in: arguments) == expected)
    }

    /// The second argument chooses the sample Mac beside `--demo`, in either order, and alone it asks for nothing.
    @Test(arguments: [
        (["16x Sight", "--demo"], DemoMac.laptop),
        (["16x Sight", "--demo", "--demo-no-battery"], .withoutBattery),
        (["16x Sight", "--demo-no-battery", "--demo"], .withoutBattery),
        (["16x Sight", "--demo", "--no-battery"], .laptop),
        (["--demo-no-battery", "--demo"], .laptop),
        (["16x Sight", "--demo-no-battery"], nil),
        (["16x Sight"], nil),
        ([], nil),
    ])
    func `the sample Mac is chosen beside the demo argument`(arguments: [String], expected: DemoMac?) {
        #expect(DemoMode.mac(in: arguments) == expected)
    }

    /// The third chooses what watched the day beside `--demo`, in any order, and alone it asks for nothing. A day only
    /// the sampling provider saw has nothing held, so the hold prompt is never asked for with it.
    @Test(arguments: [
        (["16x Sight", "--demo"], DemoObserver.everything),
        (["16x Sight", "--demo", "--demo-sampled"], .sampler),
        (["16x Sight", "--demo-sampled", "--demo-no-battery", "--demo"], .sampler),
        (["16x Sight", "--demo", "--demo-sampled", "--demo-hold"], .sampler),
        (["16x Sight", "--demo", "--sampled"], .everything),
        (["--demo-sampled", "--demo"], .everything),
        (["16x Sight", "--demo-sampled"], .everything),
        ([], .everything),
    ])
    func `what watched the day is chosen beside the demo argument`(arguments: [String], expected: DemoObserver) {
        #expect(DemoMode.observer(in: arguments) == expected)
        #expect(expected == .everything || !DemoMode.showsHold(in: arguments))
    }

    /// Demo mode opens no window by itself, so the first run is asked for beside `--demo`, and alone it is not.
    @Test(arguments: [
        (["16x Sight", "--demo", "--demo-first-run"], true),
        (["16x Sight", "--demo-first-run", "--demo-sampled", "--demo"], true),
        (["16x Sight", "--demo"], false),
        (["16x Sight", "--demo-first-run"], false),
        (["--demo-first-run", "--demo"], false),
        ([], false),
    ])
    func `the first run is asked for beside the demo argument`(arguments: [String], expected: Bool) {
        #expect(DemoMode.showsFirstRun(in: arguments) == expected)
    }

    @Test func `each launch argument has one name`() {
        #expect(DemoMode.firstRunArgument == "--demo-first-run")
        #expect(DemoMode.launchArgument == "--demo")
        #expect(DemoMode.noBatteryArgument == "--demo-no-battery")
        #expect(DemoMode.sampledArgument == "--demo-sampled")
    }

    @Test func `a session waits at the start of the sample day until it is started`() async {
        let session = DemoSession(scenario: Day.scenario)
        #expect(session.clock.now == Day.scenario.dayStart)

        let connections = session.connections.events()
        session.start()
        #expect(session.clock.now == Day.now)

        session.clock.finish()
        let events = await collect(connections)
        let appeared = events.filter(\.isAppeared)
        #expect(appeared.count == Day.scenario.connections.count)
    }

    @Test func `the sample now is Wednesday 10:02 in the time zone it is given`() throws {
        let zones = try [TimeZone.gmt, #require(TimeZone(identifier: "America/Los_Angeles"))]
        for zone in zones {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let parts = calendar.dateComponents(
                [.weekday, .hour, .minute, .second],
                from: DemoScenario.sampleNow(in: zone)
            )
            #expect(parts.weekday == 4)
            #expect(parts.hour == 10)
            #expect(parts.minute == 2)
            #expect(parts.second == 0)
        }
    }
}
