// SPDX-License-Identifier: Apache-2.0

import SightNet

/// The smallest DNS responses and ClientHellos that carry a given name, so that the differential test reaches each
/// parser's name rule through the parser's public entry point.
enum NameWireMessages {
    static let address = InternetAddress.ipv4(192, 0, 2, 1)

    /// The text split at its dots into DNS labels, or `nil` if the wire cannot carry it: an empty label (other than
    /// after one final dot) or one longer than 63 bytes. A dot inside a label is the DNS parser's own matter, tested
    /// there.
    static func labels(_ text: [UInt8]) -> [[UInt8]]? {
        var name = text
        if name.last == UInt8(ascii: ".") {
            name.removeLast()
        }
        guard !name.isEmpty else { return [] }
        let labels = name.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false).map(Array.init)
        return labels.allSatisfy { (1 ... 63).contains($0.count) } ? labels : nil
    }

    static func wire(_ labels: [[UInt8]]) -> [UInt8] {
        labels.flatMap { [UInt8($0.count)] + $0 } + [0]
    }

    /// A response to one question for `labels`, of class IN, with one A record for it.
    static func dnsAsking(_ labels: [[UInt8]]) -> [UInt8] {
        header(answers: 1) + wire(labels) + [0, 1, 0, 1] + record(owner: [0xC0, 0x0C], type: 1, data: address.octets)
    }

    /// A response to a question for `start.example`, whose answer is a CNAME from it to `labels` and an A record for
    /// `labels`.
    static func dnsAlias(to labels: [[UInt8]]) -> [UInt8] {
        let asked = wire([Array("start".utf8), Array("example".utf8)])
        let target = wire(labels)
        // The target is written in full in the CNAME record, which starts after the header, the question and the
        // CNAME record's own fixed fields: its owner pointer (2), type, class, time to live and length (10).
        let targetOffset = 12 + asked.count + 4 + 2 + 10
        let pointer: [UInt8] = [0xC0 | UInt8(targetOffset >> 8), UInt8(targetOffset & 0xFF)]
        return header(answers: 2) + asked + [0, 1, 0, 1]
            + record(owner: [0xC0, 0x0C], type: 5, data: target)
            + record(owner: pointer, type: 1, data: address.octets)
    }

    private static func header(answers: UInt8) -> [UInt8] {
        [0x12, 0x34, 0x81, 0x80, 0, 1, 0, answers, 0, 0, 0, 0]
    }

    private static func record(owner: [UInt8], type: UInt8, data: [UInt8]) -> [UInt8] {
        owner + [0, type, 0, 1, 0, 0, 0x0E, 0x10, UInt8(data.count >> 8), UInt8(data.count & 0xFF)] + data
    }

    /// A ClientHello in one record whose only extension is a server_name list of one host_name, `name`.
    static func hello(serverName name: [UInt8]) -> [UInt8] {
        let entry = [0] + uint16(name.count) + name
        let list = uint16(entry.count) + entry
        let serverName = uint16(0) + uint16(list.count) + list
        let extensions = uint16(serverName.count) + serverName
        let body = [3, 3] + [UInt8](repeating: 0, count: 32) + [0] + uint16(2) + [0x13, 0x01] + [1, 0] + extensions
        let handshake = [1, UInt8(body.count >> 16), UInt8((body.count >> 8) & 0xFF), UInt8(body.count & 0xFF)] + body
        return [22, 3, 1] + uint16(handshake.count) + handshake
    }

    private static func uint16(_ value: Int) -> [UInt8] {
        [UInt8(value >> 8), UInt8(value & 0xFF)]
    }
}
