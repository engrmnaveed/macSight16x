// SPDX-License-Identifier: Apache-2.0

/// How the app is asked to run on sample data instead of watching the Mac.
public enum DemoMode {
    /// The launch argument that starts the app in demo mode: `open -a "16x Sight" --args --demo`.
    public static let launchArgument = "--demo"

    /// The launch argument that, beside `--demo`, puts the sample day on a Mac without a battery:
    /// `open -a "16x Sight" --args --demo --demo-no-battery`. Without `--demo` it changes nothing.
    public static let noBatteryArgument = "--demo-no-battery"

    /// The launch argument that, beside `--demo`, stops the sample day at 09:40:13 and shows the hold prompt that is up
    /// then (`DemoHold`): `open -a "16x Sight" --args --demo --demo-hold`. Without `--demo` it changes nothing.
    public static let holdArgument = "--demo-hold"

    /// The launch argument that, beside `--demo`, shows the sample day as the sampling provider alone would see it
    /// (`DemoObserver.sampler`): `open -a "16x Sight" --args --demo --demo-sampled`. Without `--demo` it changes
    /// nothing. Nothing is held on such a day, so beside it `--demo-hold` changes nothing either.
    public static let sampledArgument = "--demo-sampled"

    /// The launch argument that, beside `--demo`, opens the window of the first run, which demo mode does not open by
    /// itself: `open -a "16x Sight" --args --demo --demo-first-run`. Without `--demo` it changes nothing.
    public static let firstRunArgument = "--demo-first-run"

    /// Whether a process's arguments ask for demo mode. The first argument is the program itself and is not
    /// read as a request.
    public static func isRequested(in arguments: [String]) -> Bool {
        arguments.dropFirst().contains(launchArgument)
    }

    /// The sample Mac a process's arguments ask for, in any order, or `nil` when they do not ask for demo mode.
    public static func mac(in arguments: [String]) -> DemoMac? {
        guard isRequested(in: arguments) else { return nil }
        return arguments.dropFirst().contains(noBatteryArgument) ? .withoutBattery : .laptop
    }

    /// What watches the sample day a process's arguments ask for, in any order. Everything, unless they say otherwise
    /// and ask for demo mode.
    public static func observer(in arguments: [String]) -> DemoObserver {
        isRequested(in: arguments) && arguments.dropFirst().contains(sampledArgument) ? .sampler : .everything
    }

    /// Whether a process's arguments ask for demo mode with the hold prompt, in any order. Never on a day only the
    /// sampling provider saw, which has nothing that could hold a connection.
    public static func showsHold(in arguments: [String]) -> Bool {
        isRequested(in: arguments) && arguments.dropFirst().contains(holdArgument)
            && observer(in: arguments).capabilities.canEnforce
    }

    /// Whether a process's arguments ask for demo mode with the window of the first run, in any order.
    public static func showsFirstRun(in arguments: [String]) -> Bool {
        isRequested(in: arguments) && arguments.dropFirst().contains(firstRunArgument)
    }
}
