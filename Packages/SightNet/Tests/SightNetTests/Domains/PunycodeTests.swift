// SPDX-License-Identifier: Apache-2.0

@testable import SightNet
import Testing

/// The encoder against RFC 3492 §7.1's sample strings, and its limits.
@Suite("Punycode encoder")
struct PunycodeTests {
    /// RFC 3492 §7.1, samples (A) to (S): the input code points and the encoded output.
    ///
    /// Some outputs in the RFC carry upper-case letters: the basic code points of the input, which the encoder copies
    /// as they are, and the RFC's case annotations (appendix A), which this encoder does not write. Letters stand for
    /// the same digit in either case (§5), so outputs are compared with ASCII letters folded.
    static let samples: [DomainCase<[UInt32], String>] = [
        DomainCase(
            "(A) Arabic (Egyptian)",
            [
                0x0644, 0x064A, 0x0647, 0x0645, 0x0627, 0x0628, 0x062A, 0x0643, 0x0644, 0x0645, 0x0648, 0x0634,
                0x0639, 0x0631, 0x0628, 0x064A, 0x061F,
            ],
            "egbpdaj6bu4bxfgehfvwxn"
        ),
        DomainCase(
            "(B) Chinese (simplified)",
            [0x4ED6, 0x4EEC, 0x4E3A, 0x4EC0, 0x4E48, 0x4E0D, 0x8BF4, 0x4E2D, 0x6587],
            "ihqwcrb4cv8a8dqg056pqjye"
        ),
        DomainCase(
            "(C) Chinese (traditional)",
            [0x4ED6, 0x5011, 0x7232, 0x4EC0, 0x9EBD, 0x4E0D, 0x8AAA, 0x4E2D, 0x6587],
            "ihqwctvzc91f659drss3x8bo0yb"
        ),
        DomainCase(
            "(D) Czech",
            [
                0x0050, 0x0072, 0x006F, 0x010D, 0x0070, 0x0072, 0x006F, 0x0073, 0x0074, 0x011B, 0x006E, 0x0065,
                0x006D, 0x006C, 0x0075, 0x0076, 0x00ED, 0x010D, 0x0065, 0x0073, 0x006B, 0x0079,
            ],
            "Proprostnemluvesky-uyb24dma41a"
        ),
        DomainCase(
            "(E) Hebrew",
            [
                0x05DC, 0x05DE, 0x05D4, 0x05D4, 0x05DD, 0x05E4, 0x05E9, 0x05D5, 0x05D8, 0x05DC, 0x05D0, 0x05DE,
                0x05D3, 0x05D1, 0x05E8, 0x05D9, 0x05DD, 0x05E2, 0x05D1, 0x05E8, 0x05D9, 0x05EA,
            ],
            "4dbcagdahymbxekheh6e0a7fei0b"
        ),
        DomainCase(
            "(F) Hindi (Devanagari)",
            [
                0x092F, 0x0939, 0x0932, 0x094B, 0x0917, 0x0939, 0x093F, 0x0928, 0x094D, 0x0926, 0x0940, 0x0915,
                0x094D, 0x092F, 0x094B, 0x0902, 0x0928, 0x0939, 0x0940, 0x0902, 0x092C, 0x094B, 0x0932, 0x0938,
                0x0915, 0x0924, 0x0947, 0x0939, 0x0948, 0x0902,
            ],
            "i1baa7eci9glrd9b2ae1bj0hfcgg6iyaf8o0a1dig0cd"
        ),
        DomainCase(
            "(G) Japanese (kanji and hiragana)",
            [
                0x306A, 0x305C, 0x307F, 0x3093, 0x306A, 0x65E5, 0x672C, 0x8A9E, 0x3092, 0x8A71, 0x3057, 0x3066,
                0x304F, 0x308C, 0x306A, 0x3044, 0x306E, 0x304B,
            ],
            "n8jok5ay5dzabd5bym9f0cm5685rrjetr6pdxa"
        ),
        DomainCase(
            "(I) Russian (Cyrillic)",
            [
                0x043F, 0x043E, 0x0447, 0x0435, 0x043C, 0x0443, 0x0436, 0x0435, 0x043E, 0x043D, 0x0438, 0x043D,
                0x0435, 0x0433, 0x043E, 0x0432, 0x043E, 0x0440, 0x044F, 0x0442, 0x043F, 0x043E, 0x0440, 0x0443,
                0x0441, 0x0441, 0x043A, 0x0438,
            ],
            "b1abfaaepdrnnbgefbaDotcwatmq2g4l"
        ),
        DomainCase(
            "(J) Spanish",
            [
                0x0050, 0x006F, 0x0072, 0x0071, 0x0075, 0x00E9, 0x006E, 0x006F, 0x0070, 0x0075, 0x0065, 0x0064,
                0x0065, 0x006E, 0x0073, 0x0069, 0x006D, 0x0070, 0x006C, 0x0065, 0x006D, 0x0065, 0x006E, 0x0074,
                0x0065, 0x0068, 0x0061, 0x0062, 0x006C, 0x0061, 0x0072, 0x0065, 0x006E, 0x0045, 0x0073, 0x0070,
                0x0061, 0x00F1, 0x006F, 0x006C,
            ],
            "PorqunopuedensimplementehablarenEspaol-fmd56a"
        ),
        DomainCase(
            "(K) Vietnamese",
            [
                0x0054, 0x1EA1, 0x0069, 0x0073, 0x0061, 0x006F, 0x0068, 0x1ECD, 0x006B, 0x0068, 0x00F4, 0x006E,
                0x0067, 0x0074, 0x0068, 0x1EC3, 0x0063, 0x0068, 0x1EC9, 0x006E, 0x00F3, 0x0069, 0x0074, 0x0069,
                0x1EBF, 0x006E, 0x0067, 0x0056, 0x0069, 0x1EC7, 0x0074,
            ],
            "TisaohkhngthchnitingVit-kjcr8268qyxafd2f1b9g"
        ),
        DomainCase(
            "(L)",
            [0x0033, 0x5E74, 0x0042, 0x7D44, 0x91D1, 0x516B, 0x5148, 0x751F],
            "3B-ww4c5e180e575a65lsy2b"
        ),
        DomainCase(
            "(M)",
            [
                0x5B89, 0x5BA4, 0x5948, 0x7F8E, 0x6075, 0x002D, 0x0077, 0x0069, 0x0074, 0x0068, 0x002D, 0x0053,
                0x0055, 0x0050, 0x0045, 0x0052, 0x002D, 0x004D, 0x004F, 0x004E, 0x004B, 0x0045, 0x0059, 0x0053,
            ],
            "-with-SUPER-MONKEYS-pc58ag80a8qai00g7n9n"
        ),
        DomainCase(
            "(N)",
            [
                0x0048, 0x0065, 0x006C, 0x006C, 0x006F, 0x002D, 0x0041, 0x006E, 0x006F, 0x0074, 0x0068, 0x0065,
                0x0072, 0x002D, 0x0057, 0x0061, 0x0079, 0x002D, 0x305D, 0x308C, 0x305E, 0x308C, 0x306E, 0x5834,
                0x6240,
            ],
            "Hello-Another-Way--fc4qua05auwb3674vfr0b"
        ),
        DomainCase("(O)", [0x3072, 0x3068, 0x3064, 0x5C4B, 0x6839, 0x306E, 0x4E0B, 0x0032], "2-u9tlzr9756bt3uc0v"),
        DomainCase(
            "(P)",
            [
                0x004D, 0x0061, 0x006A, 0x0069, 0x3067, 0x004B, 0x006F, 0x0069, 0x3059, 0x308B, 0x0035, 0x79D2,
                0x524D,
            ],
            "MajiKoi5-783gue6qz075azm5e"
        ),
        DomainCase(
            "(Q)",
            [0x30D1, 0x30D5, 0x30A3, 0x30FC, 0x0064, 0x0065, 0x30EB, 0x30F3, 0x30D0],
            "de-jg4avhby1noc0d"
        ),
        DomainCase("(R)", [0x305D, 0x306E, 0x30B9, 0x30D4, 0x30FC, 0x30C9, 0x3067], "d9juau41awczczp"),
        DomainCase(
            "(S) ASCII only",
            [0x002D, 0x003E, 0x0020, 0x0024, 0x0031, 0x002E, 0x0030, 0x0030, 0x0020, 0x003C, 0x002D],
            "-> $1.00 <--"
        ),
    ]

    /// Sample (H), Korean, is the longest: 69 bytes.
    static let korean: [UInt32] = [
        0xC138, 0xACC4, 0xC758, 0xBAA8, 0xB4E0, 0xC0AC, 0xB78C, 0xB4E4, 0xC774, 0xD55C, 0xAD6D, 0xC5B4, 0xB97C,
        0xC774, 0xD574, 0xD55C, 0xB2E4, 0xBA74, 0xC5BC, 0xB9C8, 0xB098, 0xC88B, 0xC744, 0xAE4C,
    ]
    static let koreanOutput = "989aomsvi5e83db1d2a355cv1e0vak1dwrv93d5xbh15a0dt30a5jpsd879ccm6fea98c"

    static func folded(_ text: String) -> [UInt8] {
        text.utf8.map(NameBytes.folded)
    }

    @Test(arguments: samples)
    func `each sample of RFC 3492 encodes as the RFC gives it`(_ sample: DomainCase<[UInt32], String>) {
        let encoded = Punycode.encode(sample.input, maximumBytes: 1024)
        #expect(encoded.map { $0.map(NameBytes.folded) } == Self.folded(sample.expected))
    }

    @Test func `the longest sample encodes, and stops when the output would pass the limit`() {
        let length = Self.koreanOutput.utf8.count
        #expect(Punycode.encode(Self.korean, maximumBytes: length) == Self.folded(Self.koreanOutput))
        #expect(Punycode.encode(Self.korean, maximumBytes: length - 1) == nil)
    }

    @Test func `basic code points alone are copied, with a delimiter`() {
        #expect(Punycode.encode([0x61, 0x62], maximumBytes: 63) == Array("ab-".utf8))
        #expect(Punycode.encode([], maximumBytes: 63) == [])
    }

    @Test func `basic code points and their delimiter count against the limit too`() {
        #expect(Punycode.encode([0x61, 0x62], maximumBytes: 3) == Array("ab-".utf8))
        #expect(Punycode.encode([0x61, 0x62], maximumBytes: 2) == nil)
        let basic = [UInt32](repeating: 0x61, count: 59)
        #expect(Punycode.encode(basic, maximumBytes: 59) == nil)
    }

    @Test func `letters it writes are lower case, and digits stand for 26 to 35`() throws {
        // (B) has digits; every letter it writes for a non-basic code point is lower case.
        let encoded = try #require(Punycode.encode(Self.samples[1].input, maximumBytes: 63))
        #expect(encoded.allSatisfy { NameBytes.isLowerLetter($0) || NameBytes.isDigit($0) })
        #expect(encoded.contains(where: NameBytes.isDigit))
    }

    /// Inputs that overflow 32 bits at each of the three places RFC 3492 §6.3 says "fail on overflow".
    static let overflows: [(String, [UInt32])] = [
        // The second pass multiplies 0xFFFFFFFF - 0x101 by two.
        ("multiplying", [0x100, 0xFFFF_FFFF, 0xFFFF_FFFF]),
        // The second pass adds (0x555555D7 - 0x82) times three, which is 0xFFFFFFFF, to a delta of one.
        ("adding", [0x81, 0x81, 0x5555_55D7]),
        // The second pass adds (0x333333B5 - 0x82) times five, which is 0xFFFFFFFF, to a delta of four, after three
        // basic code points: the sum wraps to three, not to zero, so a check for a zero sum would miss it.
        ("adding, wrapping to a sum that is not zero", [0x81, 0x41, 0x41, 0x41, 0x3333_33B5]),
        // The second pass brings delta to 0xFFFFFFFF, and then counts the smaller code point before it.
        ("counting a smaller code point", [0x81, 0x8000_0081]),
    ]

    @Test(arguments: overflows)
    func `an input that would overflow 32 bits is refused, not wrapped`(_ step: String, input: [UInt32]) {
        // RFC 3492 §6.4: the only restriction on the input is that it be non-negative, so overflow is checked.
        #expect(Punycode.encode(input, maximumBytes: 1024) == nil, "\(step)")
    }

    @Test func `inputs just short of each overflow encode`() {
        #expect(Punycode.encode([0x81, 0x81, 0x5555_55D6], maximumBytes: 1024) != nil)
        #expect(Punycode.encode([0x81, 0x8000_0080], maximumBytes: 1024) != nil)
    }

    @Test func `the largest code point Unicode has encodes`() {
        #expect(Punycode.encode([0x10FFFF], maximumBytes: 63) != nil)
    }
}
