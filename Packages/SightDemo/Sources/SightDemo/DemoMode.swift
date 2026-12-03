// SPDX-License-Identifier: Apache-2.0

/// How the app is asked to run on sample data instead of watching the Mac.
public enum DemoMode {
    /// The launch argument that starts the app in demo mode: `open -a "16x Sight" --args --demo`.
    public static let launchArgument = "--demo"

    /// Whether a process's arguments ask for demo mode. The first argument is the program itself and is not
    /// read as a request.
    public static func isRequested(in arguments: [String]) -> Bool {
        arguments.dropFirst().contains(launchArgument)
    }
}
