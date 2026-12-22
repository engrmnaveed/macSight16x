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
        case .newForMac: "New: no app on this Mac other than a browser has contacted it before"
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

    /// The kinds of actor are called agent, bot, app and system (copy guide §2): macOS is "macOS", never "this system".
    @Test(arguments: [
        (Subject.Kind.agent, "this agent"), (.bot, "this bot"), (.app, "this app"), (.system, "macOS"),
        (.possibleAgent, "this program"), (.program, "this program"), (.notKnown, "this program"),
    ])
    func `the kinds of actor are named as the guide names them`(_ kind: Subject.Kind, _ actor: String) throws {
        #expect(try Self.text(.newForActor(historyComplete: true), actor: kind) == "New for \(actor)")
        #expect(try Self.text(.newForActor(historyComplete: false), actor: kind) == "May be new for \(actor)")
        #expect(try Self.text(.upload(2_100_000, .moreThanKnownUsual, .new), points: 3, actor: kind)
            == "Upload: 2.1 MB, more than \(actor) usually sends to a new service")
    }

    @Test func `macOS is named macOS, not this system`() throws {
        let all = try [
            Self.text(.newForActor(historyComplete: true), actor: .system),
            Self.text(.upload(2_100_000, .moreThanKnownUsual, .new), points: 3, actor: .system),
        ]
        for words in all {
            #expect(words.contains("macOS"))
            #expect(!words.contains("this system"))
        }
    }

    // MARK: What is new, and what Sight can say of it

    /// A known destination left out of the table to fit, or held in a record that cannot be read, only looks new
    /// (policy-engine §8.2), so the words for a newness read from a history that is not whole say that it may be.
    @Test func `newness read from a history that is not whole says only that it may be new`() throws {
        #expect(try Self.text(.newForActor(historyComplete: false), points: 2) == "May be new for this agent")
        #expect(try Self.text(.newForMac(historyComplete: false)) == "May be new for this Mac")
        #expect(try Self.text(.newForMac(historyComplete: false), actor: .app) == "May be new for this Mac")
    }

    @Test func `newness from a whole history is the guide's and the policy's words`() throws {
        #expect(try Self.text(.newForActor(historyComplete: true), points: 2) == "New for this agent")
        #expect(try Self.text(.newForMac(historyComplete: true))
            == "New: no app on this Mac other than a browser has contacted it before")
    }

    // MARK: The name

    /// Both are the row "a bare address with no name", since a name nothing ties to the address is no evidence of where
    /// it goes. Only the first may say there is no name; the second is true of one name and of several, of the
    /// program's own word and of a DNS answer.
    @Test func `an address none of whose names is tied to it is not said to have none`() throws {
        #expect(try Self.text(.bareAddress, points: 2) == "It has no name, only an address")
        #expect(try Self.text(.onlyClaimedName, points: 2) == "It has no name Sight can confirm, only an address")
        #expect(DecisionSignal.Fact.onlyClaimedName.kind == .bareAddress)
        #expect(try DecisionSignal(.onlyClaimedName, points: 2).strength == .medium)
    }

    /// Both are the row "destination unrecognized". The connection's own line names a service for the second, so only
    /// the first may say that Sight doesn't recognize it.
    @Test func `a destination whose owner is not certain is not said to be unknown to Sight`() throws {
        #expect(try Self.text(.notRecognized) == "Sight doesn't recognize it")
        #expect(try Self.text(.ownerNotCertain) == "Sight can't tell whose it is")
        #expect(DecisionSignal.Fact.ownerNotCertain.kind == .notRecognized)
        #expect(try DecisionSignal(.ownerNotCertain, points: 1).strength == .light)
    }

    // MARK: The upload

    @Test(arguments: [
        (UInt64(1_200_000), "1.2 MB"), (640_000, "640 KB"), (512, "512 bytes"), (1, "1 byte"),
        (61_000_000, "61 MB"), (999_999, "1.0 MB"), (UInt64(Int64.max), "9.2 EB"),
    ])
    func `an upload's amount is the formatter's, in both of its forms`(_ bytes: UInt64, _ amount: String) throws {
        #expect(try Self.text(.upload(bytes, .moreThanKnownUsual, .new), points: 3)
            == "Upload: \(amount), more than this agent usually sends to a new service")
        #expect(try Self.text(.upload(bytes, .notCompared, .new, overSizeLimit: true), points: 3)
            == "Upload: \(amount), a large amount to send to a new service")
    }

    /// Every combination of what the upload was compared with, whether it is over the size limit and what is said of
    /// its destination, with the words it gets or the refusal (`DecisionRefusal`). The comparison with "usually" is
    /// made only where the usual is known (a destination said to be new then follows), "a new service" only with a
    /// whole history, "a service that may be new to it" where it is not whole, and nothing of the destination where it
    /// is not said to be new (policy-engine §4, §8.2). The first row is the guide's (§8); every other form is a
    /// proposal.
    static let moreThanUsualNew = "Upload: 1.2 MB, more than this agent usually sends to a new service"
    static let moreThanUsualMayBeNew =
        "Upload: 1.2 MB, more than this agent usually sends to a service that may be new to it"

    static let uploads = [
        UploadCase(.moreThanKnownUsual, .new, false, moreThanUsualNew),
        UploadCase(.moreThanKnownUsual, .new, true, moreThanUsualNew),
        UploadCase(.moreThanKnownUsual, .mayBeNew, false, moreThanUsualMayBeNew),
        UploadCase(.moreThanKnownUsual, .mayBeNew, true, moreThanUsualMayBeNew),
        UploadCase(.moreThanKnownUsual, .notSaid, false, nil),
        UploadCase(.moreThanKnownUsual, .notSaid, true, nil),
        UploadCase(.notCompared, .new, true, "Upload: 1.2 MB, a large amount to send to a new service"),
        UploadCase(
            .notCompared, .mayBeNew, true,
            "Upload: 1.2 MB, a large amount to send to a service that may be new to it"
        ),
        UploadCase(.notCompared, .notSaid, true, "Upload: 1.2 MB, a large amount to send"),
        UploadCase(.notCompared, .new, false, "Upload: 1.2 MB to a new service"),
        UploadCase(.notCompared, .mayBeNew, false, "Upload: 1.2 MB to a service that may be new to it"),
        UploadCase(.notCompared, .notSaid, false, nil),
    ]

    @Test(arguments: uploads.indices)
    func `an upload says what it was compared with and where it went, and no more`(_ index: Int) throws {
        let row = Self.uploads[index]
        let fact = DecisionSignal.Fact.upload(
            1_200_000,
            row.comparison,
            row.destination,
            overSizeLimit: row.overSizeLimit
        )
        if let words = row.words {
            #expect(try Self.text(fact, points: 3) == words)
        } else {
            #expect(throws: DecisionRefusal.self) { try DecisionSignal(fact, points: 3) }
        }
    }

    @Test func `the table holds all twelve combinations once`() {
        #expect(Self.uploads.count == 12)
        let keys = Self.uploads.map { "\($0.comparison) \($0.destination) \($0.overSizeLimit)" }
        #expect(Set(keys).count == 12)
    }

    /// Policy-engine §4 gives one sentence for two conditions: more than five times the actor's usual, or over 10 MB.
    /// "More than this agent usually sends" is said only where the usual is known and exceeded: with no usual known
    /// (§8.2: an actor with none "counts as usually uploading nothing", which any upload exceeds) or with only the size
    /// limit met, it would claim what Sight does not know.
    @Test func `an upload not compared with a known usual is never said to be more than usual`() throws {
        for destination in [DecisionSignal.DestinationNewness.new, .mayBeNew] {
            for overSizeLimit in [true, false] {
                let fact = DecisionSignal.Fact.upload(
                    12_000_000,
                    .notCompared,
                    destination,
                    overSizeLimit: overSizeLimit
                )
                let words = try Self.text(fact, points: 3)
                #expect(!words.contains("usually") && !words.contains("more than"), "\(words)")
            }
        }
    }

    @Test func `an upload says a new service only with a whole history`() throws {
        for comparison in DecisionSignal.UploadComparison.allCases {
            let fact = DecisionSignal.Fact.upload(1_200_000, comparison, .mayBeNew, overSizeLimit: true)
            let words = try Self.text(fact, points: 3)
            #expect(!words.contains("new service"), "\(words)")
            #expect(words.contains("may be new to it"), "\(words)")
        }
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

/// One combination of what an upload was compared with, whether it is over the size limit and what is said of its
/// destination, with the words it gets.
struct UploadCase {
    let comparison: DecisionSignal.UploadComparison
    let destination: DecisionSignal.DestinationNewness
    let overSizeLimit: Bool
    /// The words, or `nil` for a combination the input refuses.
    let words: String?

    init(
        _ comparison: DecisionSignal.UploadComparison,
        _ destination: DecisionSignal.DestinationNewness,
        _ overSizeLimit: Bool,
        _ words: String?
    ) {
        self.comparison = comparison
        self.destination = destination
        self.overSizeLimit = overSizeLimit
        self.words = words
    }
}
