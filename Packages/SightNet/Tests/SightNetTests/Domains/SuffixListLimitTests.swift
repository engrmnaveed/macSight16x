// SPDX-License-Identifier: Apache-2.0

@testable import SightNet
import Testing

/// Every limit of the reader: a list at the limit is read, and one past it is refused.
@Suite("Public suffix list limits")
struct SuffixListLimitTests {
    typealias Fixture = SuffixFixture

    @Test func `the file's size is checked before anything else`() {
        let tooLarge = [UInt8](repeating: 0xFF, count: PublicSuffixLimits.fileBytes + 1)
        #expect(Fixture.refusal(tooLarge) == .tooLarge)
        #expect(Fixture.refusal([0xEF, 0xBB, 0xBF] + tooLarge) == .tooLarge)
    }

    @Test func `a file of exactly the largest size is read, and one byte more is refused`() {
        let list = Fixture.bytes(icann: ["example"])
        let line = Array(("//" + String(repeating: "x", count: PublicSuffixLimits.lineBytes - 2) + "\n").utf8)
        var file = list
        while file.count + line.count <= PublicSuffixLimits.fileBytes {
            file += line
        }
        file += Array(("//" + String(repeating: "x", count: PublicSuffixLimits.fileBytes - file.count - 3) + "\n")
            .utf8)
        #expect(file.count == PublicSuffixLimits.fileBytes)
        #expect(Fixture.refusal(file) == nil)
        #expect(Fixture.refusal(file + [0x0A]) == .tooLarge)
    }

    @Test func `a line of the longest length is read, and one byte more is refused`() {
        let longest = "//" + String(repeating: "x", count: PublicSuffixLimits.lineBytes - 2)
        #expect(Fixture.refusal(icann: [longest]) == nil)
        #expect(Fixture.refusal(icann: [longest + "x"]) == .lineTooLong)
        let longRule = "example " + String(repeating: "x", count: PublicSuffixLimits.lineBytes - 7)
        #expect(Fixture.refusal(icann: [longRule]) == .lineTooLong)
    }

    @Test func `the most lines are read, and one line more is refused`() {
        let fixed = Fixture.text(icann: ["example"]).split(separator: "\n", omittingEmptySubsequences: false).count - 1
        let blank = PublicSuffixLimits.lines - fixed
        let most = Array(Fixture.text(icann: ["example"] + [String](repeating: "", count: blank)).utf8)
        #expect(Fixture.refusal(most) == nil)
        let tooMany = Array(Fixture.text(icann: ["example"] + [String](repeating: "", count: blank + 1)).utf8)
        #expect(Fixture.refusal(tooMany) == .tooManyLines)
        // A last line with no line feed is a line too.
        #expect(Fixture.refusal(most + Array("//".utf8)) == .tooManyLines)
    }

    @Test func `the most rules are read, and one rule more is refused`() {
        let rules = (0 ..< PublicSuffixLimits.rules).map { "r\($0).example" }
        #expect(Fixture.refusal(icann: rules) == nil)
        #expect(Fixture.refusal(icann: rules + ["one-more.example"]) == .tooManyRules)
    }
}
