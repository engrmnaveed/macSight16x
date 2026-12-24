// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet
import Testing

/// Seeded random text against the address reader. It never traps or hangs; whatever it reads is written back as text
/// that reads the same; and on text with no prefix length it agrees with the system's own reader of address text,
/// `inet_pton`, byte for byte. Past the time limit an input ran away: the whole package took up to 130 seconds on
/// GitHub.
@Suite(.timeLimit(.minutes(10)))
struct AddressPrefixRandomTests {
    static let seeds: Range<UInt64> = 0 ..< 20000

    /// Pieces random text is built from: digits, hex letters in both cases, the separators, and things that must be
    /// refused (a zone, brackets, a space, a sign, non-ASCII digits and a full-width dot).
    static let pieces: [String] = [
        "0", "1", "2", "5", "9", "00", "25", "255", "256", "010", "a", "F", "ff", "db8", "ffff", "12345",
        ":", ":", "::", ".", ".", "/", "%", "[", "]", " ", "+", "-", "x", "g",
        "\u{0661}", "\u{FF10}", "\u{FF0E}", "\u{00E9}",
    ]

    /// Valid address text the mutations start from.
    static let valid: [String] = [
        "203.0.113.7", "0.0.0.0", "255.255.255.255", "203.0.113.0/24", "::", "::1", "2001:db8::1",
        "2001:db8:0:0:1:0:0:1", "1:2:3:4:5:6:7:8", "::ffff:203.0.113.7", "64:ff9b::198.51.100.1", "fe80::/10",
        "1:2:3:4:5:6:1.2.3.4", "2001:db8::/32",
    ]

    static func text(seed: UInt64) -> String {
        var random = SuffixRandom(state: seed)
        if random.chance(50) {
            return (0 ..< random.below(14)).map { _ in random.pick(pieces) }.joined()
        }
        var scalars = Array(random.pick(valid).unicodeScalars)
        for _ in 0 ..< 1 + random.below(3) {
            let place = random.below(scalars.count + 1)
            switch random.below(3) {
            case 0:
                scalars.insert(contentsOf: random.pick(pieces).unicodeScalars, at: place)
            case 1 where place < scalars.count:
                scalars.remove(at: place)
            default:
                if place < scalars.count, let piece = random.pick(pieces).unicodeScalars.first {
                    scalars[place] = piece
                }
            }
        }
        return String(String.UnicodeScalarView(scalars))
    }

    /// The rules this reader keeps and the system's reader does not. On this system `inet_pton` reads an IPv4 part with
    /// a zero before its other digits as decimal (`010` as ten, where other readers take eight), reads a group of more
    /// than four hex digits when its value fits (`002001`), and ignores everything after a `%`, brackets included. Each
    /// is refused here, with these reasons.
    static let stricter: [AddressTextRefusal] = [.leadingZero, .partOutOfRange, .zone, .brackets]

    /// The system's reading of address text with no prefix length, or `nil` where it refuses it.
    static func reference(_ text: String) -> InternetAddress? {
        var four = in_addr()
        if text.withCString({ inet_pton(AF_INET, $0, &four) }) == 1 {
            return InternetAddress(octets: withUnsafeBytes(of: &four) { Array($0) })
        }
        var six = in6_addr()
        if text.withCString({ inet_pton(AF_INET6, $0, &six) }) == 1 {
            return InternetAddress(octets: withUnsafeBytes(of: &six) { Array($0) })
        }
        return nil
    }

    @Test func `random text is read or refused, and what is read is written back as text that reads the same`() throws {
        var read = 0
        var compared = 0
        for seed in Self.seeds {
            let text = Self.text(seed: seed)
            let prefix: AddressPrefix
            do throws(AddressTextRefusal) {
                prefix = try AddressPrefix(text: text)
                read += 1
            } catch {
                // Refused. The system's reader must refuse it too, unless the text has a prefix length, which the
                // system's reader does not read, or breaks a rule the system's reader does not keep.
                if !text.contains("/") {
                    compared += 1
                    #expect(
                        Self.reference(text) == nil || Self.stricter.contains(error),
                        "seed \(seed): \(text.debugDescription), \(error)"
                    )
                }
                continue
            }
            // No bit past the length is set, whatever the text.
            #expect(AddressPrefix(address: prefix.address, length: prefix.length) == prefix, "seed \(seed)")
            #expect(try AddressPrefix(text: prefix.text) == prefix, "seed \(seed)")
            #expect(try AddressPrefix(text: prefix.text).text == prefix.text, "seed \(seed)")
            if !text.contains("/") {
                compared += 1
                #expect(Self.reference(text) == prefix.address, "seed \(seed)")
                #expect(Self.reference(prefix.text) == prefix.address, "seed \(seed)")
            }
        }
        // The seeds reach both outcomes often enough to mean something.
        #expect(read > Self.seeds.count / 20)
        #expect(compared > Self.seeds.count / 2)
    }

    @Test func `every IPv6 address of random groups is written back in a form that reads the same`() throws {
        var random = SuffixRandom(state: 7)
        for _ in 0 ..< 20000 {
            // Groups that are often zero, so runs of zeros of every length and place come up.
            let octets = (0 ..< 8).flatMap { _ -> [UInt8] in
                random.chance(60) ? [0, 0] : [UInt8(random.below(256)), UInt8(random.below(256))]
            }
            let address = try #require(InternetAddress(octets: octets))
            let prefix = try #require(AddressPrefix(address: address, length: 128))
            #expect(try AddressPrefix(text: prefix.text) == prefix)
            #expect(Self.reference(prefix.text) == address)
            #expect(!prefix.text.contains(":::"))
        }
    }
}
