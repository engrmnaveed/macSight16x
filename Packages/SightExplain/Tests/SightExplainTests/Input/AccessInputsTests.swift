// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// What apps hold, use and expose: permissions and listening ports.
struct AccessInputsTests {
    // MARK: Permissions

    /// One permission line of the copy guide's sample day (§3 and §8, "Permissions").
    struct Line: Sendable, CustomTestStringConvertible {
        let line: String
        let build: @Sendable () throws -> PermissionEvent

        var testDescription: String {
            line
        }
    }

    static let lines: [Line] = [
        Line(line: "Zoom used your microphone for 43 min") {
            try PermissionEvent(
                subject: Subjects.observed("Zoom"),
                permission: .microphone,
                happening: .used(from: SampleTime.at(9, 2), for: .known(.seconds(43 * 60)))
            )
        },
        Line(line: "Zoom used your microphone, for how long not known") {
            try PermissionEvent(
                subject: Subjects.observed("Zoom"),
                permission: .microphone,
                happening: .used(from: SampleTime.at(9, 2), for: .unknown(.notReported))
            )
        },
        Line(line: "Raycast was given Accessibility") {
            try PermissionEvent(
                subject: Subjects.observed("Raycast"),
                permission: .accessibility,
                happening: .granted(date: SampleTime.at(0, 0))
            )
        },
        Line(line: "Claude Code can read all your files through Terminal") {
            try PermissionEvent(
                subject: Subjects.registered("Claude Code"),
                permission: .fullDiskAccess,
                happening: .inherited(through: Subjects.observed("Terminal"))
            )
        },
        Line(line: "Loom can use your camera and hasn't in 90 days") {
            try PermissionEvent(
                subject: Subjects.observed("Loom"),
                permission: .camera,
                happening: .unused(for: .seconds(90 * 86400))
            )
        },
        Line(line: "Sight can see that Raycast has Accessibility, not what it does with it") {
            try PermissionEvent(
                subject: Subjects.observed("Raycast"),
                permission: .accessibility,
                happening: .useNotVisible
            )
        },
    ]

    @Test(arguments: lines)
    func `every permission line of the sample day can be made`(_ line: Line) throws {
        _ = try line.build()
    }

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a use whose length is not known stays unknown, with its reason`(_ reason: UnknownReason) throws {
        let event = try PermissionEvent(
            subject: Subjects.observed("Zoom"),
            permission: .microphone,
            happening: .used(from: SampleTime.at(9, 2), for: .unknown(reason))
        )
        guard case let .used(_, length) = event.happening else {
            Issue.record("not a use")
            return
        }
        #expect(length.unknownReason == reason)
        #expect(length != .known(.zero))
    }

    @Test func `a length of time below zero is refused, and zero is not`() throws {
        for length in [Duration.seconds(-1), .milliseconds(-1), .seconds(Int64.min)] {
            #expect(throws: InputRefusal.negativeDuration) {
                try PermissionEvent(
                    subject: Subjects.observed("Zoom"),
                    permission: .microphone,
                    happening: .used(from: SampleTime.at(9, 2), for: .known(length))
                )
            }
            #expect(throws: InputRefusal.negativeDuration) {
                try PermissionEvent(
                    subject: Subjects.observed("Loom"),
                    permission: .camera,
                    happening: .unused(for: length)
                )
            }
        }
        _ = try PermissionEvent(
            subject: Subjects.observed("Zoom"),
            permission: .microphone,
            happening: .used(from: SampleTime.at(9, 2), for: .known(.zero))
        )
    }

    /// The pattern counts days ("hasn't in 90 days"): under one it would read "hasn't in 0 seconds" or "hasn't in 5 h".
    @Test func `a grant unused for less than a day is refused, and a day is not`() throws {
        for length in [Duration.zero, .milliseconds(1), .seconds(1), .seconds(5 * 3600), .milliseconds(86_399_999)] {
            #expect(throws: InputRefusal.unusedForLessThanADay) {
                try PermissionEvent(
                    subject: Subjects.observed("Loom"),
                    permission: .camera,
                    happening: .unused(for: length)
                )
            }
        }
        for length in [Duration.seconds(86400), .seconds(90 * 86400)] {
            _ = try PermissionEvent(
                subject: Subjects.observed("Loom"),
                permission: .camera,
                happening: .unused(for: length)
            )
        }
    }

    @Test(arguments: [Subject.Kind.agent, .bot, .system, .possibleAgent, .program, .notKnown])
    func `access inherited through something that is not an app is refused`(_ kind: Subject.Kind) throws {
        let through: Subject = switch kind {
        case .agent: try Subjects.registered("Codex")
        case .bot: try Subjects.bot("OpenClaw")
        case .system: try Subjects.system()
        case .notKnown: try Subjects.notKnown()
        default: try Subjects.observed("tool", kind: kind)
        }
        #expect(throws: InputRefusal.permissionNotThroughAnApp) {
            try PermissionEvent(
                subject: Subjects.registered("Claude Code"),
                permission: .fullDiskAccess,
                happening: .inherited(through: through)
            )
        }
    }

    @Test func `every permission has a case`() {
        #expect(PermissionKind.allCases.count == 6)
        #expect(PermissionKind.allCases.contains(.documentsFolder))
    }

    // MARK: Exposure

    @Test func `the sample day's three exposures can be made`() throws {
        let anywhere = try Exposure(
            subject: Subjects.bot("OpenClaw"),
            reach: .known(.anyDeviceOnYourNetwork),
            port: .known(8787)
        )
        let postgres = try Exposure(
            subject: Subjects.observed("Postgres"),
            reach: .known(.thisMacOnly),
            port: .known(5432)
        )
        let devServer = try Exposure(
            subject: Subjects.registered("Cursor", rule: .executablePath),
            reach: .known(.thisMacOnly),
            port: .known(3000)
        )
        #expect(anywhere.reach == .known(.anyDeviceOnYourNetwork))
        #expect(anywhere.port == .known(8787))
        #expect(postgres.reach == .known(.thisMacOnly))
        #expect(devServer.port == .known(3000))
    }

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a listener whose reach or port is not known stays unknown, with its reason`(_ reason: UnknownReason) throws {
        let exposure = try Exposure(subject: Subjects.bot("OpenClaw"), reach: .unknown(reason), port: .unknown(reason))
        #expect(exposure.reach.unknownReason == reason)
        #expect(exposure.port.unknownReason == reason)
        #expect(exposure.reach != .known(.thisMacOnly))
        #expect(exposure.port != .known(0))
    }

    // MARK: Printing

    @Test func `printing these inputs shows no name`() throws {
        let subject = try Subjects.observed("do-not-print-program")
        let inherited = try Subjects.observed("do-not-print-through")
        let event = try PermissionEvent(
            subject: subject,
            permission: .camera,
            happening: .inherited(through: inherited)
        )
        let exposure = Exposure(subject: subject, reach: .known(.thisMacOnly), port: .known(1))
        let printed: [(Any, String)] = [(event, "<permission event>"), (exposure, "<exposure>")]
        for (input, placeholder) in printed {
            var dumped = ""
            dump(input, to: &dumped)
            #expect(String(describing: input) == placeholder)
            #expect(!dumped.contains("do-not-print"))
            #expect(Mirror(reflecting: input).children.isEmpty)
        }
        var happening = ""
        dump(event.happening, to: &happening)
        #expect(!happening.contains("do-not-print"))
    }
}
