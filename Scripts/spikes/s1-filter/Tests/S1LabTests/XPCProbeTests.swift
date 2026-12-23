// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Lab
@testable import S1Shared
import Testing

/// `xpc-probe` against bundles made here, in a temporary folder, that name a Mach service nothing registers: no
/// installed app is read, and no filter is reached.
@Suite(.timeLimit(.minutes(10)))
struct XPCProbeTests {
    /// A service name in the documentation domain, which no process on any Mac registers.
    static let absentService = "org.example.s1-lab-tests.absent"

    /// A made-up app with the given system extensions, each with the Info.plist given (nil for none).
    static func app(_ extensions: [String: [String: Any]?]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "s1-lab-tests-" + UUID().uuidString, directoryHint: .isDirectory
        )
        let app = root.appending(path: "Made Up.app", directoryHint: .isDirectory)
        for (name, info) in extensions {
            let contents = app.appending(components: "Contents", "Library", "SystemExtensions", name, "Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            if let info {
                let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                try data.write(to: contents.appending(path: "Info.plist"))
            }
        }
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        return app
    }

    static func info(service: String) -> [String: Any] {
        ["CFBundleIdentifier": "org.example.made-up.filter", "NetworkExtension": ["NEMachServiceName": service]]
    }

    static func remove(_ app: URL) {
        try? FileManager.default.removeItem(at: app.deletingLastPathComponent())
    }

    @Test func `a service that does not exist is refused, and its name and path stay out of the report`() async throws {
        let app = try Self.app(["org.example.made-up.filter.systemextension": Self.info(service: Self.absentService)])
        defer { Self.remove(app) }
        // XPC's refusal ends this, not the limit: that would give no answer.
        let record = await XPCProbe.run(app: app, answerWithinNs: LabWaits.ceilingNs)
        #expect(record.outcome == .refused)
        #expect(record.elapsedNs > 0)
        var report = LabReportTests.full
        report.xpcProbe = record
        let data = try #require(Lab.json(report))
        let text = try #require(String(bytes: data, encoding: .utf8))
        for leaked in [Self.absentService, "example", "Made Up", "s1-lab-tests", app.path] {
            #expect(!text.contains(leaked), "\(leaked)")
        }
    }

    @Test func `the probe of a service that does not exist answers refused, not no answer`() async {
        let outcome = await XPCProbe.probe(service: Self.absentService, answerWithinNs: LabWaits.ceilingNs)
        #expect(outcome == .refused)
    }

    @Test func `no extension, or two, is not a probe`() async throws {
        for extensions: [String: [String: Any]?] in [
            [:],
            [
                "a.systemextension": Self.info(service: Self.absentService),
                "b.systemextension": Self.info(service: Self.absentService),
            ],
            ["a.appex": Self.info(service: Self.absentService)],
        ] {
            let app = try Self.app(extensions)
            defer { Self.remove(app) }
            #expect(await XPCProbe.run(app: app).outcome == .extensionNotFound)
        }
        #expect(await XPCProbe.run(app: URL(fileURLWithPath: "/nonexistent/Made Up.app")).outcome == .extensionNotFound)
    }

    @Test func `an extension with no service name, or one of another shape, is not probed`() async throws {
        let shapes: [[String: Any]?] = [
            nil, ["CFBundleIdentifier": "x"], ["NetworkExtension": ["NEMachServiceName": 7]],
            Self.info(service: ""), Self.info(service: "made up/../name"), Self.info(service: "made$(up)"),
            Self.info(service: String(repeating: "a", count: XPCProbe.nameLimit + 1)),
        ]
        for info in shapes {
            let app = try Self.app(["x.systemextension": info])
            defer { Self.remove(app) }
            #expect(await XPCProbe.run(app: app).outcome == .serviceNameNotFound)
        }
    }

    @Test func `a service name is letters, digits, dots, dashes and underscores, and not too long`() {
        #expect(XPCProbe.isServiceName("EXAMPLETM1.com.example.made-up_name.filter"))
        for name in ["", "a b", "a/b", "a\u{0}b", "é", String(repeating: "a", count: 129)] {
            #expect(!XPCProbe.isServiceName(name), "\(name.utf8.count)")
        }
    }
}
