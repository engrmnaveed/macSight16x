// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// Every classifier on empty, over-long and hostile byte strings: none traps, each gives a fixed case, and none keeps
/// anything of an input between calls (the same inputs in the other order give the same answers). That an input
/// cannot be kept at all is the compiler's: each classifier takes a `Span`, which cannot outlive the call.
struct HostileInputTests {
    /// What every classifier says of one input.
    private struct Answers: Equatable {
        var service: ServiceReading
        var subject: SubjectBucket
        var process: ProcessBucket
        var processAsTeam: ProcessBucket
        var watch: WatchTarget
        var home: Bool
    }

    private static func answers(_ bytes: [UInt8], own: OwnIdentity, home: HomeFolder) -> Answers {
        withObserved(bytes) { input in
            withObserved(Samples.team) { team in
                Answers(
                    service: PermissionClassifier.classify(service: input),
                    subject: SubjectClassifier.bucket(identity: input, type: .bundleID, own: own),
                    process: ProcessClassifier.bucket(
                        signingID: input,
                        teamID: team,
                        facts: SigningFacts(category: SignatureCategory.development),
                        own: own
                    ),
                    processAsTeam: ProcessClassifier.bucket(
                        signingID: input,
                        teamID: input,
                        facts: SigningFacts(isPlatformBinary: true),
                        own: own
                    ),
                    watch: WatchList.target(of: input, home: home),
                    home: HomeFolder.validated(input) != nil
                )
            }
        }
    }

    @Test func `hostile inputs give fixed cases, and the same ones in either order`() throws {
        let own = try Samples.own()
        let home = try Samples.home()
        let forward = Samples.hostile.map { Self.answers($0, own: own, home: home) }
        let backward = Samples.hostile.reversed().map { Self.answers($0, own: own, home: home) }
        #expect(forward == backward.reversed())
        for answer in forward {
            #expect(!answer.home)
            #expect(answer.subject == .other)
            #expect(answer.process == .ours)
            #expect(answer.processAsTeam == .apple)
            #expect(answer.service.kind == .other)
        }
    }

    @Test func `over-long inputs are refused by length, before any byte is compared`() throws {
        let own = try Samples.own()
        let home = try Samples.home()
        let long = Array(repeating: UInt8(ascii: "/"), count: ObservedBytes.longest + 1)
        let answers = Self.answers(long, own: own, home: home)
        #expect(answers.service.form == .tooLong)
        #expect(answers.watch == .tooLong)
    }

    @Test func `comparisons never read past either end`() {
        let constant = Array("abc".utf8)
        // Each answer is taken before it is checked: a span cannot be handed to the checking macro.
        let short = withObserved("ab") { observed in
            [
                ObservedBytes.matches(observed, at: 0, constant),
                ObservedBytes.matches(observed, at: -1, constant),
                ObservedBytes.matches(observed, at: 3, []),
                ObservedBytes.ends(observed, at: 5, with: constant),
                ObservedBytes.ends(observed, at: -1, with: constant),
                ObservedBytes.allLetters(observed, upTo: 3),
            ]
        }
        #expect(short == [false, false, false, false, false, false])
        #expect(withObserved("ab") { ObservedBytes.matches($0, at: 2, []) })
        let empty = withObserved("") { [ObservedBytes.equals($0, []), ObservedBytes.equals($0, constant)] }
        #expect(empty == [true, false])
    }
}
