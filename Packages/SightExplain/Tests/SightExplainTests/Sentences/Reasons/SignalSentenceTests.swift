// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// A sentence for every signal of policy-engine §4's table: the words each row gives, the numbers through the
/// formatter, the nouns by what the actor is, and what each says when it cannot say more than the policy knows.
struct SignalSentenceTests {
    // swiftlint:disable cyclomatic_complexity
    /// The sentence of each kind's sample (`DecisionSignalTests.sample`), from an exhaustive switch: a kind added later
    /// fails to compile until it has its words here, and fails `every kind has a sentence` if it has none.
    static func expected(_ kind: DecisionSignal.Kind) -> String {
        switch kind {
        case .autonomousActor: "An agent made it"
        case .newForActor: "New for this agent"
        case .newForMac: "New: no app on this Mac has contacted it before"
        case .movesDataOut: "This kind of service is often used to move data out"
        case .bareAddress: "It has no name, only an address"
        case .notRecognized: "Sight doesn't recognize it"
        case .largeUpload: "Upload: 1.2 MB, more than this agent usually sends to a new service"
        case .sensitiveRead: "12 seconds earlier it read your AWS credentials file"
        case .unusualPort: "Unusual port (8787)"
        case .manyLocalDevices: "It contacted 14 devices on your network"
        case .away: "You were away"
        case .lowersScore: "It's a package registry, which makes it look less unusual"
        }
    }

    // swiftlint:enable cyclomatic_complexity

    static func sentence(
        _ fact: DecisionSignal.Fact,
        points: Int = 1,
        actor: Subject.Kind = .agent
    ) throws -> Sentence {
        try Sentence.signal(DecisionSignal(fact, points: points), actor: actor, context: Words.context)
    }

    static func text(_ fact: DecisionSignal.Fact, points: Int = 1, actor: Subject.Kind = .agent) throws -> String {
        try sentence(fact, points: points, actor: actor).text
    }

    /// The ticket's check: a test that fails if a signal has no sentence.
    @Test(arguments: DecisionSignal.Kind.allCases)
    func `every kind has a sentence, which says something`(_ kind: DecisionSignal.Kind) throws {
        let sample = try DecisionSignalTests.sample(kind)
        let sentence = Sentence.signal(sample, actor: .agent, context: Words.context)
        #expect(!sentence.text.isEmpty)
        #expect(sentence.lead == nil)
        #expect(sentence.text == Self.expected(kind))
        #expect(sentence.reading(.styled).text == sentence.text)
    }

    @Test func `no two kinds read the same`() {
        let texts = DecisionSignal.Kind.allCases.map(Self.expected)
        #expect(Set(texts).count == texts.count)
    }

    /// A signal is a short line in a list (C1, B10), with no final stop: the guide's own lines have none. It starts
    /// with a capital letter, or with the digits of the time a read came before ("12 seconds earlier it read …").
    @Test(arguments: DecisionSignal.Kind.allCases)
    func `a signal's line has no final stop, and starts with a capital letter or a digit`(
        _ kind: DecisionSignal.Kind
    ) {
        let text = Self.expected(kind)
        #expect(!text.hasSuffix("."))
        #expect(text.first?.isUppercase == true || text.first?.isNumber == true)
    }

    @Test(arguments: DecisionSignal.Kind.allCases)
    func `no signal's sentence holds a name, so none has a span`(_ kind: DecisionSignal.Kind) throws {
        let sentence = try Sentence.signal(DecisionSignalTests.sample(kind), actor: .agent, context: Words.context)
        #expect(sentence.reading(.plain).names.isEmpty)
        #expect(sentence.reading(.styled).names.isEmpty)
    }

    // MARK: Who made it

    @Test func `the context signal says an agent or a bot made it`() throws {
        #expect(try Self.text(.autonomousActor(.agent), points: 2) == "An agent made it")
        #expect(try Self.text(.autonomousActor(.bot), points: 2) == "A bot made it")
    }

    @Test(arguments: [
        (Subject.Kind.agent, "agent"), (.bot, "bot"), (.app, "app"), (.system, "system"),
        (.possibleAgent, "program"), (.program, "program"), (.notKnown, "program"),
    ])
    func `the kinds of actor are named as the guide names them`(_ kind: Subject.Kind, _ noun: String) throws {
        #expect(try Self.text(.newForActor(historyComplete: true), actor: kind) == "New for this \(noun)")
        #expect(try Self.text(.largeUpload(bytes: 2_100_000, basis: .moreThanUsual), points: 3, actor: kind)
            == "Upload: 2.1 MB, more than this \(noun) usually sends to a new service")
    }

    // MARK: What is new, and what Sight can say of it

    /// Leaving a known destination out of the table only makes it look new (policy-engine §8.2), so the words for a
    /// newness read from history that is not whole claim only what the history holds.
    @Test func `newness read from a history that is not whole says only what the history holds`() throws {
        #expect(try Self.text(.newForActor(historyComplete: false), points: 2)
            == "Not in the history Sight keeps for this agent")
        #expect(try Self.text(.newForMac(historyComplete: false))
            == "Not in the history Sight keeps for this Mac")
        #expect(try Self.text(.newForMac(historyComplete: false), actor: .app)
            == "Not in the history Sight keeps for this Mac")
    }

    @Test func `newness from a whole history is the guide's and the policy's words`() throws {
        #expect(try Self.text(.newForActor(historyComplete: true), points: 2) == "New for this agent")
        #expect(try Self.text(.newForMac(historyComplete: true)) == "New: no app on this Mac has contacted it before")
    }

    // MARK: The upload

    @Test(arguments: [
        (UInt64(1_200_000), "1.2 MB"), (640_000, "640 KB"), (512, "512 bytes"), (1, "1 byte"),
        (61_000_000, "61 MB"), (999_999, "1.0 MB"), (UInt64(Int64.max), "9.2 EB"),
    ])
    func `an upload's amount is the formatter's, in both of its forms`(_ bytes: UInt64, _ amount: String) throws {
        #expect(try Self.text(.largeUpload(bytes: bytes, basis: .moreThanUsual), points: 3)
            == "Upload: \(amount), more than this agent usually sends to a new service")
        #expect(try Self.text(.largeUpload(bytes: bytes, basis: .largeAlone), points: 3)
            == "Upload: \(amount), a large amount to send to a new service")
    }

    /// Policy-engine §4 gives one sentence for two conditions: more than five times the actor's usual, or over 10 MB.
    /// Over 10 MB alone is not "more than this agent usually sends", which an agent that usually sends 20 MB would
    /// make false, so the words for it say no more than the amount.
    @Test func `an upload that is large and no more than usual is not said to be more than usual`() throws {
        let words = try Self.text(.largeUpload(bytes: 12_000_000, basis: .largeAlone), points: 3)
        #expect(words == "Upload: 12 MB, a large amount to send to a new service")
        #expect(!words.contains("usually"))
        #expect(!words.contains("more than"))
    }

    // MARK: The sensitive read

    @Test(arguments: [
        (SensitiveThing.sshKey, "your SSH key"), (.awsCredentials, "your AWS credentials file"),
        (.googleCloudLogin, "your Google Cloud login"), (.gitHubCLILogin, "your GitHub CLI login"),
        (.npmToken, "your npm token"), (.dockerLogin, "your Docker login"), (.environmentFile, "a .env file"),
        (.kubernetesConfig, "your Kubernetes config"),
    ])
    func `every kind of thing read has its words`(_ thing: SensitiveThing, _ words: String) throws {
        #expect(try Self.text(.sensitiveRead(thing, before: .seconds(12)), points: 4)
            == "12 seconds earlier it read \(words)")
    }

    @Test(arguments: [
        (Duration.seconds(1), "1 second earlier it read"), (.seconds(2), "2 seconds earlier it read"),
        (.seconds(59), "59 seconds earlier it read"), (.seconds(60), "1 min earlier it read"),
        (.seconds(90), "1 min earlier it read"), (.seconds(120), "2 min earlier it read"),
        // Under a second is never "0 seconds": a length of time of 0 is never said (copy guide §7, views §12.8).
        (.zero, "A moment earlier it read"), (.milliseconds(400), "A moment earlier it read"),
        (.milliseconds(999), "A moment earlier it read"),
    ])
    func `the time before the read is the formatter's, singular and plural, and never zero`(
        _ before: Duration,
        _ words: String
    ) throws {
        #expect(try Self.text(.sensitiveRead(.npmToken, before: before), points: 4) == "\(words) your npm token")
    }

    @Test func `the words name no path, no file name and no value`() throws {
        for thing in SensitiveThing.allCases {
            let words = try Self.text(.sensitiveRead(thing, before: .seconds(5)), points: 4)
            #expect(!words.contains("/"))
            #expect(!words.contains("~"))
        }
    }

    // MARK: The port and the devices

    @Test(arguments: [(UInt16(8787), "8787"), (1, "1"), (65535, "65535"), (5432, "5432"), (10000, "10000")])
    func `a port is its digits, never grouped as a count`(_ port: UInt16, _ digits: String) throws {
        #expect(try Self.text(.unusualPort(port)) == "Unusual port (\(digits))")
    }

    @Test(arguments: [
        (1, "It contacted 1 device on your network"), (2, "It contacted 2 devices on your network"),
        (14, "It contacted 14 devices on your network"), (1450, "It contacted 1,450 devices on your network"),
    ])
    func `devices are counted by the formatter, one and many`(_ count: Int, _ words: String) throws {
        #expect(try Self.text(.manyLocalDevices(count), points: 2) == words)
    }

    // MARK: The services that lower what Sight makes of it

    @Test(arguments: [
        (DecisionSignal.Lowering.modelProvider, "It's a model provider, which makes it look less unusual"),
        (.codeHosting, "It's a code hosting service, which makes it look less unusual"),
        (.packageRegistry, "It's a package registry, which makes it look less unusual"),
    ])
    func `each category that lowers the score says what it is`(
        _ lowering: DecisionSignal.Lowering,
        _ words: String
    ) throws {
        #expect(try Self.text(.lowersScore(lowering), points: -2) == words)
    }

    // MARK: What a sentence never says

    @Test func `no sentence shows a number the policy keeps inside: a score, points or a weight`() {
        let banned = ["point", "score", "weight", "%", "+", "-2", "threshold"]
        for kind in DecisionSignal.Kind.allCases {
            let words = Self.expected(kind).lowercased()
            for word in banned {
                #expect(!words.contains(word), "\(kind): \(word)")
            }
        }
    }

    @Test func `no sentence judges, alarms or claims more than was seen`() {
        let banned = [
            "!", "suspicious", "threat", "attack", "breach", "alert", "warning", "malicious", "dangerous", "stolen",
            "leak", "exfiltrat", "blocked", "protect", "safe", "secure", "impossible", "guarantee", "fully",
        ]
        for kind in DecisionSignal.Kind.allCases {
            let words = Self.expected(kind).lowercased()
            for word in banned {
                #expect(!words.contains(word), "\(kind): \(word)")
            }
        }
    }

    // MARK: Words

    @Test func `the keys are one for each form, and no two read the same`() {
        let keys = SignalKey.allCases
        #expect(Set(keys.map { $0.text("A", "B", "C", "D") }).count == keys.count)
        #expect(Set(NounKey.allCases.map { $0.text() }).count == NounKey.allCases.count)
    }
}
