// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// M2-11: the system's own name has a span, of an origin no observed text and no data file can give, so the timeline's
/// view styles "macOS" as it styles every other name (ruling D5) and can tell the system from a program that merely
/// calls itself "macOS". The plain reading does not change: the span adds no character to either reading.
extension NameRulePropertyTests {
    /// The system's word, as the package writes it.
    static let systemWord = "macOS"

    /// Every sentence a subject stands in as the actor: each connection form at every depth, the 4× Actor column, and
    /// the sentences that are not a connection's (the read, the exposure, each permission pattern, the status).
    static func actorSentences(_ subject: Subject) throws -> [Sentence] {
        let watermark = SampleTime.watermark(SampleTime.now)
        let bursts = try actorBursts(subject)
        let connections = bursts.flatMap { burst in
            Depth.allCases.compactMap { depth in
                Sentence.connection(burst, at: watermark, depth: depth, context: Words.context)
            }
        }
        let columns = bursts.map { Sentence.connectionActor($0, context: Words.context) }
        return try connections + columns + EventNameRuleTests.sentences(actor: subject)
    }

    /// Where the system's word stands in a text, as character offsets.
    static func occurrences(of word: String, in text: String) -> [Range<Int>] {
        LineReader.occurrences(of: word, in: text)
    }

    @Test func `the system's own name is one span of the system's origin wherever a sentence names it`() throws {
        var named = 0
        for sentence in try Self.actorSentences(Subjects.system()) {
            #expect(sentence.reading(.plain).text == sentence.reading(.styled).text)
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                let text = reading.text
                let system = reading.names.filter { $0.origin == .system }
                #expect(system.count == Self.occurrences(of: Self.systemWord, in: text).count, "\(text)")
                for span in system {
                    #expect(text[span.range] == Self.systemWord)
                    #expect(span.slot == .actor)
                    #expect(!span.isObserved)
                }
                named += system.count
            }
        }
        #expect(named > 0)
    }

    @Test func `the system on weaker ground, or a subject not known, has no span of the system's origin`(
    ) throws {
        let sentences = try Self.actorSentences(Subjects.system(strength: .remembered))
            + Self.actorSentences(Subjects.notKnown())
        for sentence in sentences {
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                #expect(!reading.names.contains { $0.origin == .system }, "\(reading.text)")
                for span in reading.names {
                    #expect(!reading.text[span.range].contains(Self.systemWord))
                }
            }
        }
    }

    /// Programs that call themselves by the system's name, as the reserved names read it.
    static let callsItselfMacOS = ["macOS", "MacOS", "macOS:", "\u{FF4D}\u{FF41}\u{FF43}\u{FF2F}\u{FF33}"]

    @Test(arguments: callsItselfMacOS)
    func `a program that calls itself macOS is marked, observed, and never reads as the system`(_ name: String) throws {
        let system = try Self.actorSentences(Subjects.system())
        let program = try Self.actorSentences(Subjects.observed(name, kind: .program))
        #expect(system.count == program.count)
        var compared = 0
        for (systemSentence, programSentence) in zip(system, program) {
            for kind in SentenceReading.Kind.allCases {
                let systemReading = systemSentence.reading(kind)
                let programReading = programSentence.reading(kind)
                #expect(!programReading.names.contains { $0.origin == .system }, "\(programReading.text)")
                for span in programReading.names where span.slot != .destination {
                    #expect(span.origin == .observed)
                }
                guard systemReading.names.contains(where: { $0.origin == .system }) else { continue }
                // Where the system is named, the program's line differs in its words, not only in its span.
                #expect(programReading.text != systemReading.text, "\(programReading.text)")
                #expect(programReading.text.localizedCaseInsensitiveContains("a program named"))
                compared += 1
            }
        }
        #expect(compared > 0)
    }

    @Test func `the system's span marker decodes to the system's origin, and never as observed`() throws {
        for slot in NameSpan.Slot.allCases {
            for origin in NameSpan.Origin.allCases {
                for quoting in [(false, false), (true, false), (false, true), (true, true)] {
                    let start = NameMarker.Start(
                        slot: slot,
                        origin: origin,
                        isQuotedInStyledText: quoting.0,
                        isQuotedInPlainText: quoting.1
                    )
                    #expect(NameMarker.isMarker(start.scalar))
                    #expect(NameMarker.Start(start.scalar) == start)
                }
            }
        }
        // A marker that would say both observed and the system's stands for no start, and leaves no character behind.
        let both = try #require(Unicode.Scalar(NameMarker.firstStart + 0b1001000))
        #expect(NameMarker.Start(both) == nil)
        let reading = Sentence(body: String(both) + "macOS" + String(NameMarker.end) + " talked to GitHub.")
            .reading(.styled)
        #expect(reading.text == "macOS talked to GitHub.")
        #expect(reading.names.isEmpty)
    }
}
