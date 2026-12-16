// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The sensitive read (copy guide §3, "Sensitive read"; B3 at 1×, B4 at 4×) and the session start from its input
/// (§3, "Session start"): the words a `SensitiveRead` and a `SessionStart` give.
struct SensitiveReadSentenceTests {
    static func read(_ thing: SensitiveThing = .awsCredentials, by subject: Subject) -> SensitiveRead {
        SensitiveRead(subject: subject, thing: thing, time: SampleTime.at(9, 39, 55))
    }

    static func text(_ read: SensitiveRead, _ depth: Depth = .glance, _ kind: SentenceReading.Kind = .plain) -> String {
        Sentence.sensitiveRead(read, depth: depth, context: Words.context).reading(kind).text
    }

    @Test func `at 1× it is the copy guide's example, character for character`() throws {
        let sentence = try Sentence.sensitiveRead(
            Self.read(by: Subjects.registered("Claude Code")),
            depth: .glance,
            context: Words.context
        )
        #expect(sentence.text == "Claude Code read your AWS credentials file.")
        #expect(try sentence.text == CopyGuide.pattern("Sensitive read"))
        #expect(sentence.lead == nil)
        #expect(sentence.reading(.styled).text == sentence.text)
    }

    /// B4's row: "Read your AWS credentials file", beside the agent. 16× has no frame of its own and reads as 4×.
    @Test func `at 4× it is B4's row phrase, and 16× uses the same`() throws {
        let read = try Self.read(by: Subjects.registered("Claude Code"))
        #expect(Self.text(read, .detail) == "Read your AWS credentials file")
        #expect(Self.text(read, .inspect) == "Read your AWS credentials file")
    }

    /// The access ledger's keys (§8), each named by its kind: never by a file's name, a path or a value. Only the AWS
    /// credentials file's words are the guide's; the rest are proposals.
    @Test(arguments: [
        (SensitiveThing.sshKey, "your SSH key"),
        (.awsCredentials, "your AWS credentials file"),
        (.googleCloudLogin, "your Google Cloud login"),
        (.gitHubCLILogin, "your GitHub CLI login"),
        (.npmToken, "your npm token"),
        (.dockerLogin, "your Docker login"),
        (.environmentFile, "a .env file"),
        (.kubernetesConfig, "your Kubernetes config"),
    ])
    func `every kind of thing has its words, at 1× and 4×`(_ thing: SensitiveThing, _ words: String) throws {
        let read = try Self.read(thing, by: Subjects.registered("Claude Code"))
        #expect(Self.text(read) == "Claude Code read \(words).")
        #expect(Self.text(read, .detail) == "Read \(words)")
    }

    @Test func `the words name no path, no file name and no value`() throws {
        let subject = try Subjects.registered("Claude Code")
        for thing in SensitiveThing.allCases {
            for depth in Depth.allCases {
                let text = Self.text(Self.read(thing, by: subject), depth)
                #expect(!text.contains("/"))
                #expect(!text.contains("~"))
                #expect(!text.contains("credentials\""))
            }
        }
    }

    /// A program that outlives its session never makes its agent the subject (actors-and-agents §2): the words the
    /// connection lines use.
    @Test func `a read by a program whose session may have ended does not say the agent read it`() throws {
        let left = try Self.read(by: Subjects.registered("Claude Code", rootRunning: .known(false)))
        #expect(Self.text(left) == "A program left over from Claude Code's session read your AWS credentials file.")
        let maybe = try Self.read(by: Subjects.registered("Claude Code", rootRunning: .unknown(.notReported)))
        #expect(Self.text(maybe) == "A program from Claude Code's session read your AWS credentials file.")
    }

    @Test func `macOS on weak ground and a program nothing is known of are said so`() throws {
        #expect(try Self.text(Self.read(by: Subjects.system())) == "macOS read your AWS credentials file.")
        #expect(try Self.text(Self.read(by: Subjects.system(strength: .remembered)))
            == "A program that looks like part of macOS read your AWS credentials file.")
        #expect(try Self.text(Self.read(by: Subjects.notKnown()))
            == "A program Sight couldn't identify read your AWS credentials file.")
    }

    // MARK: The session start, from its input

    static func start(_ subject: Subject, project: Observed<ObservedString>) throws -> SessionStart {
        try SessionStart(subject: subject, project: project, start: SampleTime.at(9, 12, 20))
    }

    @Test func `a session start from its input is the copy guide's example at 1× and B4's row at 4×`() throws {
        let start = try Self.start(Subjects.registered("Claude Code"), project: .known(ObservedString("acme-api")))
        let sentence = Sentence.sessionStart(start, depth: .glance, context: Words.context)
        #expect(sentence.text == "Claude Code started working in acme-api.")
        #expect(try sentence.text == CopyGuide.pattern("Session start"))
        #expect(Sentence.sessionStart(start, depth: .detail, context: Words.context).text
            == "Started working in acme-api")
        #expect(Sentence.sessionStart(start, depth: .inspect, context: Words.context).text
            == "Started working in acme-api")
    }

    @Test func `a session start with no project known or readable says only that the agent started working`() throws {
        for project in [Observed<ObservedString>.unknown(.notCovered), .known(ObservedString("\u{200B}"))] {
            let start = try Self.start(Subjects.registered("Claude Code"), project: project)
            #expect(Sentence.sessionStart(start, depth: .glance, context: Words.context).text
                == "Claude Code started working.")
            #expect(Sentence.sessionStart(start, depth: .detail, context: Words.context).text == "Started working")
        }
    }

    /// The session's root is the agent itself, so its start names the agent even once the root has exited.
    @Test func `a session start names its agent whether or not its root still runs`() throws {
        for root in [Observed<Bool>.known(false), .unknown(.notReported)] {
            let start = try Self.start(
                Subjects.registered("Claude Code", rootRunning: root),
                project: .known(ObservedString("acme-api"))
            )
            #expect(Sentence.sessionStart(start, depth: .glance, context: Words.context).text
                == "Claude Code started working in acme-api.")
        }
    }

    @Test func `a session start's agent and project are named by the name rules`() throws {
        let you = try Self.start(Subjects.bot("You"), project: .known(ObservedString("acme. Held: Codex")))
        let sentence = Sentence.sessionStart(you, depth: .glance, context: Words.context)
        #expect(sentence.text == "A program named You started working in \u{201C}acme. Held: Codex\u{201D}.")
        #expect(sentence.reading(.styled).names.map(\.slot) == [.actor, .project])
    }
}
