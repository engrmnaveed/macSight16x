// SPDX-License-Identifier: Apache-2.0

/// The table's apps with processes of their own, one row each: pid, name, path, then
/// [share of the Mac's CPU, memory in bytes, bytes read a second, bytes written a second, watts].
extension SampleUsage {
    static let claudeCode = SampleApp("Claude Code", in: "/Applications/Claude Code.app", [
        SampleUse(47102, "node", "Contents/Resources/node", [0.063, 1_020_000_000, 3_100_000, 1_900_000, 1.60]),
        SampleUse(47388, "node", "Contents/Resources/node", [0.018, 380_000_000, 1_200_000, 700_000, 0.50]),
        SampleUse(47533, "node", "Contents/Resources/node", [0.002, 80_000_000, 200_000, 0, 0.10]),
        SampleUse(47240, "git", "Contents/Resources/git", [0.007, 24_000_000, 100_000, 0, 0.20]),
    ])

    static let xcode = SampleApp("Xcode", in: "/Applications/Xcode.app", [
        SampleUse(944, "Xcode", "Contents/MacOS/Xcode", [0.030, 2_254_857_830, 5_700_000, 900_000, 0.90]),
        SampleUse(971, "SourceKitService", Self.xcodeTools + "SourceKitService", [
            0.011, 671_088_640, 1_900_000, 300_000, 0.30,
        ]),
        SampleUse(1903, "swift-frontend", Self.xcodeTools + "swift-frontend", [
            0.004, 325_058_560, 1_000_000, 200_000, 0.10,
        ]),
        SampleUse(
            1912,
            "swift-frontend",
            Self.xcodeTools + "swift-frontend",
            [0.002, 12_000_000, 200_000, 100_000, 0.03]
        ),
        SampleUse(960, "XCBBuildService", "Contents/SharedFrameworks/XCBuild.framework/XCBBuildService", [
            0.002, 157_286_400, 400_000, 100_000, 0.05,
        ]),
        SampleUse(962, "swift-plugin-server", Self.xcodeTools + "swift-plugin-server", [
            0.001, 10_000_000, 200_000, 0, 0.02,
        ]),
    ])

    /// Where Xcode keeps its command line tools, inside its bundle.
    private static let xcodeTools = "Contents/Developer/usr/bin/"

    static let cursor = SampleApp("Cursor", in: "/Applications/Cursor.app", [
        SampleUse(46010, "Cursor", "Contents/MacOS/Cursor", [0.010, 230_000_000, 0, 300_000, 0.25]),
        SampleUse(46011, "Cursor Helper (Renderer)", Self.cursorHelper, [0.012, 310_000_000, 0, 30000, 0.30]),
        SampleUse(46012, "Cursor Helper (GPU)", Self.cursorHelper, [0.004, 110_000_000, 0, 0, 0.10]),
        SampleUse(46013, "Cursor Helper (Plugin)", Self.cursorHelper, [0.006, 180_000_000, 0, 30000, 0.17]),
        SampleUse(46014, "Cursor Helper", Self.cursorHelper, [0.001, 22_000_000, 0, 0, 0.02]),
        SampleUse(46016, "node", "Contents/Resources/app/node", [0.004, 190_000_000, 100_000, 20000, 0.12]),
        SampleUse(46018, "Cursor Helper (Renderer)", Self.cursorHelper, [0.002, 160_000_000, 0, 10000, 0.06]),
        SampleUse(46019, "rg", "Contents/Resources/app/rg", [0.0005, 18_000_000, 100_000, 0, 0.02]),
        SampleUse(46029, "node", "Contents/Resources/app/node", [0.0005, 70_000_000, 0, 10000, 0.06]),
    ])

    /// The helper program all of Cursor's renderers, plug-in hosts and GPU processes run.
    private static let cursorHelper = "Contents/Frameworks/Cursor Helper.app/Contents/MacOS/Cursor Helper"

    static let slack = SampleApp("Slack", in: "/Applications/Slack.app", [
        SampleUse(915, "Slack", "Contents/MacOS/Slack", [0.004, 150_000_000, 150_000, 50000, 0.08]),
        SampleUse(916, "Slack Helper (Renderer)", Self.slackHelper, [0.004, 280_000_000, 100_000, 30000, 0.10]),
        SampleUse(917, "Slack Helper (GPU)", Self.slackHelper, [0.001, 80_000_000, 20000, 10000, 0.05]),
        SampleUse(918, "Slack Helper", Self.slackHelper, [0.0005, 60_000_000, 20000, 10000, 0.03]),
        SampleUse(919, "Slack Helper (Plugin)", Self.slackHelper, [0.0005, 101_088_640, 10000, 0, 0.04]),
    ])

    /// The helper program all of Slack's renderers and plug-in hosts run.
    private static let slackHelper = "Contents/Frameworks/Slack Helper.app/Contents/MacOS/Slack Helper"
}
