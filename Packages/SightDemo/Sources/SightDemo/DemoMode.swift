// SPDX-License-Identifier: Apache-2.0

/// How the app is asked to run on sample data instead of watching the Mac.
public enum DemoMode {
    /// The launch argument that starts the app in demo mode: `open -a "16x Sight" --args --demo`.
    public static let launchArgument = "--demo"

    /// The launch argument that, beside `--demo`, puts the sample day on a Mac without a battery:
    /// `open -a "16x Sight" --args --demo --demo-no-battery`. Without `--demo` it changes nothing.
    public static let noBatteryArgument = "--demo-no-battery"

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
}
