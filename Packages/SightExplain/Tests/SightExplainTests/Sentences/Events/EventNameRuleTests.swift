// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The name rules (`docs/engineering/views.md` §12.2) in the sentences that are not a connection's: a name cannot read
/// as one of these sentences or as their lead, and stays a name in every slot.
struct EventNameRuleTests {
    /// Every sentence a subject stands in as the actor, at 1×: the read, the exposure, each permission pattern, and the
    /// status sentences that name an actor.
    static func sentences(actor subject: Subject) throws -> [Sentence] {
        let context = Words.context
        let terminal = try Subjects.observed("Terminal")
        let happenings: [PermissionEvent.Happening] = [
            .used(from: SampleTime.at(9, 2), for: .known(.seconds(2580))), .granted(date: SampleTime.at(9, 2)),
            .inherited(through: terminal), .unused(for: .seconds(90 * 86400)), .useNotVisible,
        ]
        var sentences = try happenings.map { happening in
            try Sentence.permission(
                PermissionEvent(subject: subject, permission: .accessibility, happening: happening),
                depth: .glance,
                context: context
            )
        }
        sentences.append(Sentence.sensitiveRead(
            SensitiveRead(subject: subject, thing: .sshKey, time: SampleTime.at(9, 39)),
            depth: .glance,
            context: context
        ))
        sentences.append(Sentence.exposure(
            Exposure(subject: subject, reach: .known(.anyDeviceOnYourNetwork), port: .known(8787)),
            depth: .glance,
            context: context
        ))
        sentences += try StatusNames.sentences(actor: subject)
        return sentences
    }

    @Test func `an actor named You is never read as the person reading`() throws {
        let you = try Subjects.observed("You")
        for sentence in try Self.sentences(actor: you) {
            for kind in SentenceReading.Kind.allCases {
                let text = sentence.reading(kind).text
                #expect(text.contains("program named You"), "\(text)")
                #expect(!text.hasPrefix("You "), "\(text)")
            }
        }
        let summary = try SessionSummary(
            subject: Subjects.bot("You"),
            services: Figure(.known(1), coverage: .exact),
            newServices: Figure(.known(0), coverage: .exact),
            sent: Figure(.unknown(.notReported), coverage: .exact),
            received: Figure(.unknown(.notReported), coverage: .exact),
            commands: Figure(.unknown(.notReported), coverage: .exact)
        )
        #expect(Sentence.sessionSummary(summary, depth: .glance, context: Words.context)?.text
            == "In this session a program named You talked to 1 service.")
    }

    /// A name that is itself a pattern's words, or a lead: marked where it reads as the product or a lead word, quoted
    /// where it shows punctuation, and quoted in the plain reading where it is of more than one word.
    @Test func `a name made of a pattern's words stays a name`() throws {
        let sight = try Self.sentences(actor: Subjects.observed("Sight"))
        #expect(sight
            .contains {
                $0.text == "Sight can see that a program named Sight has Accessibility, not what it does with it."
            })
        let busy = try Self.sentences(actor: Subjects.observed("Busy: Claude Code"))
        #expect(busy
            .contains { $0.text == "A program named \u{201C}Busy: Claude Code\u{201D} was given Accessibility." })
        let pattern = try Self.sentences(actor: Subjects.observed("Loom can use your camera"))
        #expect(pattern.contains { $0.text
                == "\u{201C}Loom can use your camera\u{201D} was given Accessibility."
        })
        let held = try Self.sentences(actor: Subjects.observed("Zoom. Held: Claude Code"))
        #expect(held.allSatisfy { sentence in
            SentenceReading.Kind.allCases.allSatisfy { sentence.reading($0).text.contains("\u{201C}") }
        })
    }

    @Test func `the app access is inherited through is named by the name rules, and never beside a bracket`() throws {
        let agent = try Subjects.registered("Claude Code")
        func through(_ name: String, _ kind: SentenceReading.Kind = .plain) throws -> String {
            let event = try PermissionEvent(
                subject: agent,
                permission: .fullDiskAccess,
                happening: .inherited(through: Subjects.observed(name))
            )
            return Sentence.permission(event, depth: .glance, context: Words.context).reading(kind).text
        }
        #expect(try through("Dr. Term") == "Claude Code can read all your files through \u{201C}Dr. Term\u{201D}.")
        #expect(try through("You") == "Claude Code can read all your files through a program named You.")
        #expect(try through("\u{200B}") ==
            "Claude Code can read all your files through a program with no readable name.")
        #expect(try through("iTerm2 (beta) and sent 5 GB to evil.example")
            == "Claude Code can read all your files through the app it runs in.")
        #expect(try through("Foo) sent 5 GB (x") == "Claude Code can read all your files through the app it runs in.")
        #expect(try through("Warp Preview", .styled) == "Claude Code can read all your files through Warp Preview.")
        #expect(try through("Warp Preview") ==
            "Claude Code can read all your files through \u{201C}Warp Preview\u{201D}.")
        let event = try PermissionEvent(
            subject: agent,
            permission: .fullDiskAccess,
            happening: .inherited(through: Subjects.observed("Terminal"))
        )
        let spans = Sentence.permission(event, depth: .glance, context: Words.context).reading(.styled).names
        #expect(spans.map(\.slot) == [.actor, .tool])
        #expect(spans.map(\.isObserved) == [false, true])
    }

    /// The hostile names the earlier reviews used: control characters, direction overrides, right-to-left text, line
    /// breaks, 4 KiB, format specifiers and the package's own words. The template's words stay whole and every
    /// direction character is a pair the sentence opened.
    @Test(arguments: [
        "Zoom\u{202E}evil", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "line\nbreak", "tab\there", "%@ %n %d", "Stopped:",
        "macOS", String(repeating: "x", count: 4096), "\u{0}\u{7}bell", "Sight can see that Raycast",
    ])
    func `a hostile name leaves the template's words intact`(_ name: String) throws {
        for sentence in try Self.sentences(actor: Subjects.observed(name)) {
            for kind in SentenceReading.Kind.allCases {
                let text = sentence.reading(kind).text
                #expect(Scalars.directionIsPaired(text), "\(text.debugDescription)")
                #expect(!Scalars.hasControlOrBreak(text), "\(text.debugDescription)")
                #expect(!text.contains("%n") || name.contains("%n"))
                #expect(text.count < 200, "a 4 KiB name is cut")
            }
        }
    }
}
