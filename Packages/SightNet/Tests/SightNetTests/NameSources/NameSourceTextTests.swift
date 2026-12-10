// SPDX-License-Identifier: Apache-2.0

import SightNet
import Testing

private let capitals = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ".utf8)
private let smalls = Array("abcdefghijklmnopqrstuvwxyz".utf8)
private let kept = Array("0123456789-_".utf8)

/// What the name rule does to one byte in a label: the byte as it is given (a capital letter made small), or `nil`
/// where the byte makes the name unusable. Written out here from the rule in `name-sources.md` §2.3, not from the
/// code's arithmetic.
private func given(_ byte: UInt8) -> UInt8? {
    if let index = capitals.firstIndex(of: byte) {
        return smalls[index]
    }
    return smalls.contains(byte) || kept.contains(byte) ? byte : nil
}

@Suite("Name rule: every byte")
struct NameSourceTextTests {
    @Test func `every byte in a DNS label is kept, lowercased, or makes the name unusable`() {
        var usable = 0
        for value in 0 ... 255 {
            let byte = UInt8(value)
            var message = DNSMessageBuilder(asking: "api.example.com", [.address(.pointer(12), .ipv4(192, 0, 2, 10))])
            message.questions[0].name = .wire([1, byte] + DNSMessageBuilder.labels("example") + [0])
            let reading = readDNS(message.bytes)
            guard let expected = given(byte) else {
                #expect(reading == .notUsed(.askedNameUnusable), "byte \(byte)")
                continue
            }
            usable += 1
            let name = String(UnicodeScalar(expected)) + ".example"
            #expect(reading.answer?.askedName.untrusted == name, "byte \(byte)")
            #expect(reading.answer?.unusableNames == 0, "byte \(byte)")
        }
        #expect(usable == 26 + 26 + 10 + 2)
    }

    @Test func `every byte in a server name follows the same rule, and the dot separates labels`() {
        var usable = 0
        for value in 0 ... 255 {
            let byte = UInt8(value)
            let text: [UInt8] = [UInt8(ascii: "a"), byte, UInt8(ascii: "b")] + Array(".example".utf8)
            var hello = ClientHelloBuilder()
            hello.extensions = [.serverNameList([(0, text)])]
            let summary = readHello(hello.bytes).summary
            guard let expected = byte == UInt8(ascii: ".") ? byte : given(byte) else {
                #expect(summary?.serverName == nil, "byte \(byte)")
                #expect(summary?.hasUnusableServerName == true, "byte \(byte)")
                continue
            }
            usable += 1
            let name = "a" + String(UnicodeScalar(expected)) + "b.example"
            #expect(summary?.nameText == name, "byte \(byte)")
            #expect(summary?.hasUnusableServerName == false, "byte \(byte)")
        }
        #expect(usable == 26 + 26 + 10 + 2 + 1)
    }
}
