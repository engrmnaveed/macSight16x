// SPDX-License-Identifier: Apache-2.0

import SightNet
import Testing

/// Every cut of every valid message, and every length field set to 0, 1, its largest value and one past what is
/// left. Nothing may trap, and a value that claims more than is left is never read as if it fit.
@Suite("Name sources: boundaries")
struct NameSourceBoundaryTests {
    @Test func `every valid DNS answer reads, and every cut of one is cut short or, if truncated, a smaller answer`()
        throws
    {
        for (name, layout) in NameSourceCorpus.dns {
            let bytes = layout.bytes
            let whole = try #require(readDNS(bytes).answer, "\(name)")
            let truncated = bytes[2] & 0x02 != 0
            let answerStart = layout.owners.first ?? bytes.count
            for cut in 0 ..< bytes.count {
                let reading = readDNS(Array(bytes.prefix(cut)))
                #expect(reading == readDNS(Array(bytes.prefix(cut))), "\(name) cut at \(cut): not the same twice")
                if let answer = reading.answer {
                    #expect(truncated || cut >= answerStart + Self.answerLength(layout), "\(name) cut at \(cut)")
                    #expect(Set(answer.addressList).isSubset(of: whole.addressList), "\(name) cut at \(cut)")
                } else {
                    #expect(reading == .malformed(.cutShort), "\(name) cut at \(cut): \(reading)")
                }
            }
        }
    }

    /// How many bytes the answer section takes, from its first record to the end of its last.
    static func answerLength(_ layout: DNSMessageBuilder.Layout) -> Int {
        guard let start = layout.owners.first else { return 0 }
        let lengths = layout.writer.lengthFields.filter { $0.name == "data length" }
        guard let last = lengths.last else { return 0 }
        let size = Int(layout.bytes[last.offset]) << 8 | Int(layout.bytes[last.offset + 1])
        return last.offset + 2 + size - start
    }

    @Test func `every DNS length field set to 0, 1, its largest value or one past what is left reads safely`() {
        var checked = 0
        for (name, layout) in NameSourceCorpus.dns {
            let bytes = layout.bytes
            for field in layout.writer.lengthFields {
                let left = bytes.count - field.offset - field.width
                let largest = field.name == "label length" ? 63 : field.maximum
                for value in Set([0, 1, largest, min(field.maximum, left + 1)]) {
                    let changed = bytes.setting(value, at: field.offset, width: field.width)
                    let reading = readDNS(changed)
                    #expect(reading == readDNS(changed), "\(name), \(field) = \(value): not the same twice")
                    checked += 1
                }
                if field.name == "data length" || field.name == "label length", left + 1 <= largest {
                    let past = readDNS(bytes.setting(left + 1, at: field.offset, width: field.width))
                    #expect(past.answer == nil || bytes[2] & 0x02 != 0, "\(name), \(field) one past: \(past)")
                }
            }
        }
        #expect(checked > 100)
    }

    @Test func `every TLS length field set to 0, 1, its largest value or one past what is left reads safely`() {
        var checked = 0
        for (name, writer) in NameSourceCorpus.tls {
            let bytes = writer.bytes
            for field in writer.lengthFields {
                let left = bytes.count - field.offset - field.width
                for value in Set([0, 1, field.maximum, min(field.maximum, left + 1)]) {
                    let changed = bytes.setting(value, at: field.offset, width: field.width)
                    let reading = readHello(changed)
                    #expect(reading == readHello(changed), "\(name), \(field) = \(value): not the same twice")
                    Self.expectStable(changed, "\(name), \(field) = \(value)")
                    checked += 1
                }
                if left + 1 <= field.maximum {
                    let past = readHello(bytes.setting(left + 1, at: field.offset, width: field.width))
                    #expect(past.summary == nil, "\(name), \(field) one past what is left: \(past)")
                }
            }
        }
        #expect(checked > 100)
    }

    @Test func `every valid hello needs more bytes at every cut, and reads whole`() {
        for (name, writer) in NameSourceCorpus.tls {
            let bytes = writer.bytes
            #expect(readHello(bytes).summary != nil, "\(name)")
            for cut in 0 ..< bytes.count {
                #expect(readHello(Array(bytes.prefix(cut))) == .needMoreBytes, "\(name) cut at \(cut)")
            }
        }
    }

    /// Every hello the tests build, valid or not: a definite answer for a prefix is the answer for the whole.
    @Test func `a definite answer never changes when more bytes arrive`() {
        var inputs = NameSourceCorpus.tls.map { ($0.name, $0.writer.bytes) }
        for (name, writer) in NameSourceCorpus.tls {
            for (index, field) in writer.lengthFields.enumerated() {
                inputs.append(("\(name) field \(index) zero", writer.bytes.setting(0, at: field.offset, width: 1)))
            }
            for index in stride(from: 0, to: writer.bytes.count, by: 7) {
                var flipped = writer.bytes
                flipped[index] ^= 0x41
                inputs.append(("\(name) byte \(index) flipped", flipped))
            }
        }
        for (name, bytes) in inputs {
            Self.expectStable(bytes, name)
        }
    }

    /// Checks every prefix of `bytes`: once one has a definite answer, every longer one has the same.
    static func expectStable(_ bytes: [UInt8], _ name: String) {
        let whole = readHello(bytes)
        var definiteAt: Int?
        for cut in 0 ..< bytes.count {
            let reading = readHello(Array(bytes.prefix(cut)))
            if reading.isDefinite {
                definiteAt = definiteAt ?? cut
                guard reading == whole else {
                    Issue.record("\(name): \(reading) at \(cut) bytes, \(whole) at all \(bytes.count)")
                    return
                }
            } else if let definiteAt {
                Issue.record("\(name): definite at \(definiteAt) bytes, then \(reading) at \(cut)")
                return
            }
        }
    }
}
