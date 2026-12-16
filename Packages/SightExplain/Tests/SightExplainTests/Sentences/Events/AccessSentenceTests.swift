// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// What an actor has been given and how it uses it (copy guide §3, from "Exposure" to "Not visible"): each guide
/// example character for character, then the forms with unknowns, then the forms at 4× and 16×. The apps and the
/// permissions are the guide's sample data (§8), for checking words only.
struct AccessSentenceTests {
    static func text(_ sentence: Sentence, _ kind: SentenceReading.Kind = .plain) -> String {
        sentence.reading(kind).text
    }

    static func exposure(
        _ subject: Subject,
        _ reach: Observed<Exposure.Reach>,
        port: Observed<UInt16>,
        _ depth: Depth = .glance
    ) -> String {
        text(Sentence.exposure(
            Exposure(subject: subject, reach: reach, port: port),
            depth: depth,
            context: Words.context
        ))
    }

    static func permission(
        _ subject: Subject,
        _ kind: PermissionKind,
        _ happening: PermissionEvent.Happening,
        _ depth: Depth = .glance
    ) throws -> String {
        let event = try PermissionEvent(subject: subject, permission: kind, happening: happening)
        return text(Sentence.permission(event, depth: depth, context: Words.context))
    }

    static let minutes43 = Duration.seconds(43 * 60)
    static let days90 = Duration.seconds(90 * 86400)

    // MARK: Exposure

    @Test func `exposure to the network is the copy guide's example, and this Mac only is its own form`() throws {
        let openClaw = try Subjects.bot("OpenClaw")
        let any = Self.exposure(openClaw, .known(.anyDeviceOnYourNetwork), port: .known(8787))
        #expect(any == "OpenClaw accepts connections from any device on your network.")
        #expect(try any == CopyGuide.pattern("Exposure"))
        let postgres = try Subjects.observed("Postgres", kind: .program)
        #expect(Self.exposure(postgres, .known(.thisMacOnly), port: .known(5432))
            == "Postgres accepts connections from this Mac only.")
    }

    /// The 4× words are the copy guide's §2 ("Open to network · port 8787", "This Mac only · port 5432"); the forms
    /// without a port, and every form whose reach is not known, are proposals. 16× reads as 4×: the input has no
    /// protocol or bound address for §2's 16× column.
    @Test func `at 4× and 16× exposure reads as the guide's vocabulary, with the port when it is known`() throws {
        let subject = try Subjects.bot("OpenClaw")
        for depth in [Depth.detail, .inspect] {
            #expect(Self.exposure(subject, .known(.anyDeviceOnYourNetwork), port: .known(8787), depth)
                == "Open to network · port 8787")
            #expect(Self.exposure(subject, .known(.thisMacOnly), port: .known(5432), depth)
                == "This Mac only · port 5432")
            #expect(Self.exposure(subject, .unknown(.notReported), port: .known(8787), depth)
                == "Accepts connections · port 8787")
            #expect(Self.exposure(subject, .known(.anyDeviceOnYourNetwork), port: .unknown(.notReported), depth)
                == "Open to network")
            #expect(Self.exposure(subject, .known(.thisMacOnly), port: .unknown(.notCovered), depth) == "This Mac only")
            #expect(Self.exposure(subject, .unknown(.notCovered), port: .unknown(.notCovered), depth)
                == "Accepts connections")
        }
    }

    /// A reach that is not known is never read as this Mac only, nor as the network: the sentence says only that it
    /// accepts connections. A port is not shown at 1× (screen-spec's shared rule: ports start at 4×), and is written
    /// as its digits, never grouped as a count.
    @Test func `an unknown reach is a form of its own, and a port never stands at 1× or with a separator`() throws {
        let subject = try Subjects.bot("OpenClaw")
        #expect(Self.exposure(subject, .unknown(.notReported), port: .known(8787)) == "OpenClaw accepts connections.")
        for reach in [
            Observed<Exposure.Reach>.known(.thisMacOnly),
            .known(.anyDeviceOnYourNetwork),
            .unknown(.notReported),
        ] {
            #expect(!Self.exposure(subject, reach, port: .known(65535)).contains("65"))
            #expect(Self.exposure(subject, reach, port: .known(65535), .detail).hasSuffix("port 65535")
                || !Self.exposure(subject, reach, port: .known(65535), .detail).contains("port"))
            #expect(!Self.exposure(subject, reach, port: .known(65535), .detail).contains("65,535"))
        }
    }

    // MARK: Permissions

    @Test func `each permission pattern is the copy guide's example, character for character`() throws {
        let zoom = try Subjects.observed("Zoom")
        let raycast = try Subjects.observed("Raycast")
        let loom = try Subjects.observed("Loom")
        let terminal = try Subjects.observed("Terminal")
        let claudeCode = try Subjects.registered("Claude Code")
        let use = try Self.permission(zoom, .microphone, .used(from: SampleTime.at(9, 2), for: .known(Self.minutes43)))
        #expect(use == "Zoom used your microphone for 43 min.")
        #expect(try use == CopyGuide.pattern("Permission use"))
        let given = try Self.permission(raycast, .accessibility, .granted(date: SampleTime.at(9, 2)))
        #expect(given == "Raycast was given Accessibility.")
        #expect(try given == CopyGuide.pattern("Permission granted"))
        let inherited = try Self.permission(claudeCode, .fullDiskAccess, .inherited(through: terminal))
        #expect(inherited == "Claude Code can read all your files through Terminal.")
        #expect(try inherited == CopyGuide.pattern("Inherited access"))
        let unused = try Self.permission(loom, .camera, .unused(for: Self.days90))
        #expect(unused == "Loom can use your camera and hasn't in 90 days.")
        #expect(try unused == CopyGuide.pattern("Unused grant"))
        let notVisible = try Self.permission(raycast, .accessibility, .useNotVisible)
        #expect(notVisible == "Sight can see that Raycast has Accessibility, not what it does with it.")
        #expect(try notVisible == CopyGuide.pattern("Not visible"))
    }

    /// B4's row for a permission use ("Used your microphone for 43 min"); the other rows are the 1× sentence without
    /// its subject, as the plan's 4× rule has it, and are proposals. 16× reads as 4×.
    @Test func `at 4× and 16× each permission pattern is its row phrase`() throws {
        let zoom = try Subjects.observed("Zoom")
        for depth in [Depth.detail, .inspect] {
            #expect(try Self.permission(
                zoom,
                .microphone,
                .used(from: SampleTime.at(9, 2), for: .known(Self.minutes43)),
                depth
            ) == "Used your microphone for 43 min")
            #expect(try Self.permission(zoom, .accessibility, .granted(date: SampleTime.at(9, 2)), depth)
                == "Was given Accessibility")
            #expect(try Self.permission(
                Subjects.registered("Claude Code"),
                .fullDiskAccess,
                .inherited(through: Subjects.observed("Terminal")),
                depth
            ) == "Can read all your files through Terminal")
            #expect(try Self.permission(zoom, .camera, .unused(for: Self.days90), depth)
                == "Can use your camera and hasn't in 90 days")
            #expect(try Self.permission(zoom, .accessibility, .useNotVisible, depth)
                == "Has Accessibility · use not visible")
        }
    }

    @Test func `a use whose length is not known says only that it was used`() throws {
        let zoom = try Subjects.observed("Zoom")
        let unknown = PermissionEvent.Happening.used(from: SampleTime.at(9, 2), for: .unknown(.notReported))
        #expect(try Self.permission(zoom, .microphone, unknown) == "Zoom used your microphone.")
        #expect(try Self.permission(zoom, .microphone, unknown, .detail) == "Used your microphone")
    }

    /// The guide's §8 table of permissions ("What it can do", B12) gives the abilities; what each permission is called
    /// and what a use of it reads as are proposals, but Accessibility's.
    @Test(arguments: [
        (PermissionKind.microphone, "use your microphone", "access to your microphone", "your microphone"),
        (.camera, "use your camera", "access to your camera", "your camera"),
        (.screenRecording, "record your screen", "access to record your screen", "screen recording"),
        (.fullDiskAccess, "read all your files", "Full Disk Access", "Full Disk Access"),
        (.accessibility, "control your Mac", "Accessibility", "Accessibility"),
        (.documentsFolder, "read your Documents folder", "access to your Documents folder", "your Documents folder"),
    ])
    func `every permission has its words in every pattern`(
        _ kind: PermissionKind,
        _ ability: String,
        _ name: String,
        _ used: String
    ) throws {
        let app = try Subjects.observed("Zoom")
        let terminal = try Subjects.observed("Terminal")
        #expect(try Self.permission(app, kind, .used(from: SampleTime.at(9, 2), for: .known(.seconds(120))))
            == "Zoom used \(used) for 2 min.")
        #expect(try Self.permission(app, kind, .granted(date: SampleTime.at(9, 2))) == "Zoom was given \(name).")
        #expect(try Self.permission(app, kind, .inherited(through: terminal))
            == "Zoom can \(ability) through Terminal.")
        #expect(try Self
            .permission(app, kind, .unused(for: Self.days90)) == "Zoom can \(ability) and hasn't in 90 days.")
        #expect(try Self.permission(app, kind, .useNotVisible)
            == "Sight can see that Zoom has \(name), not what it does with it.")
    }

    /// Lengths of time go through the formatter, as §7 writes them.
    @Test func `lengths of time are the formatter's`() throws {
        let loom = try Subjects.observed("Loom")
        #expect(try Self
            .permission(loom, .camera, .unused(for: .seconds(86400))) ==
            "Loom can use your camera and hasn't in 1 day.")
        #expect(try Self.permission(loom, .camera, .used(from: SampleTime.at(9, 2), for: .known(.seconds(7500))))
            == "Loom used your camera for 2 h 5 min.")
        #expect(try Self.permission(loom, .camera, .used(from: SampleTime.at(9, 2), for: .known(.seconds(12))))
            == "Loom used your camera for 12 seconds.")
    }

    /// §7 counts seconds from one: a use shorter than a second is never "for 0 seconds", and reads as a use whose
    /// length is not known (a proposal).
    @Test func `a use shorter than a second has no length, never 0 seconds`() throws {
        let zoom = try Subjects.observed("Zoom")
        for length in [Duration.zero, .milliseconds(999)] {
            let use = PermissionEvent.Happening.used(from: SampleTime.at(9, 2), for: .known(length))
            #expect(try Self.permission(zoom, .microphone, use) == "Zoom used your microphone.")
            for depth in [Depth.detail, .inspect] {
                #expect(try Self.permission(zoom, .microphone, use, depth) == "Used your microphone")
            }
        }
        let second = PermissionEvent.Happening.used(from: SampleTime.at(9, 2), for: .known(.seconds(1)))
        #expect(try Self.permission(zoom, .microphone, second) == "Zoom used your microphone for 1 second.")
        #expect(try Self.permission(zoom, .microphone, second, .detail) == "Used your microphone for 1 second")
    }
}
