// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture

/// Made-up messages of the protocols that TCP and UDP carry, for the seeded tests. A message is changed before it is
/// put in its packet, so the packet's lengths stay right and the change is read.
extension LayerFuzzInput {
    // MARK: DHCP

    /// The options that have a layout, in an order that is the same in every run.
    private static let dhcpCodes = DHCPOptionLayout.all.keys.sorted()

    /// A DHCP message of random options, some of them in its name fields.
    static func dhcp(_ random: inout SeededGenerator) -> [UInt8] {
        let overload = random.chance(30) ? 1 + random.below(3) : 0
        var options = overload > 0 ? Packet.option(52, [UInt8(overload)]) : []
        options += dhcpOptions(random.chance(3) ? 300 : random.below(8), &random)
        if random.chance(80) {
            options += [255] + [UInt8](repeating: 0, count: random.below(8))
        }
        if random.chance(25) {
            change(&options, &random)
        }
        var message = Packet.dhcp(
            options,
            operation: UInt8(1 + random.below(2)),
            hardware: random.chance(80) ? (1, 6) : (UInt8(random.below(33)), UInt8(random.below(20))),
            flags: random.below(65536),
            serverName: dhcpName(64, holdsOptions: overload & 2 != 0, &random),
            bootFile: dhcpName(128, holdsOptions: overload & 1 != 0, &random),
            cookie: random.chance(95) ? Packet.cookie : noise(4, &random)
        )
        if random.chance(10) {
            message.removeLast(random.below(message.count))
        }
        return message
    }

    /// What a name field has: options, a name, or nothing.
    private static func dhcpName(_ size: Int, holdsOptions: Bool, _ random: inout SeededGenerator) -> [UInt8] {
        if holdsOptions {
            return Array((dhcpOptions(random.below(6), &random) + [255]).prefix(size))
        }
        switch random.below(4) {
        case 0: return noise(random.below(size + 1), &random)
        case 1: return Array(address(&random).utf8.prefix(size))
        default: return []
        }
    }

    private static func dhcpOptions(_ count: Int, _ random: inout SeededGenerator) -> [UInt8] {
        (0 ..< count).flatMap { _ -> [UInt8] in
            if random.chance(10) {
                return [UInt8](repeating: 0, count: 1 + random.below(4))
            }
            // One in twenty has no layout here, and one in fifty a length that may be wrong.
            let code = random.chance(95) ? dhcpCodes[random.below(dhcpCodes.count)] : UInt8(1 + random.below(254))
            if case .text = DHCPOptionLayout.all[code], random.chance(80) {
                return Packet.option(code, address(&random) + (random.chance(10) ? "\0" : ""))
            }
            let lengths = (0 ... 24).filter { random.chance(2) || DHCPOptionLayout.all[code]?.takes($0) ?? true }
            let length = lengths.isEmpty ? 0 : lengths[random.below(lengths.count)]
            return Packet.option(code, noise(length, &random))
        }
    }

    // MARK: HTTP

    /// HTTP messages, or their start, one after the other. A few times there are more than are read.
    static func http(_ random: inout SeededGenerator) -> [UInt8] {
        let count = random.chance(2) ? 20 : random.chance(30) ? 2 + random.below(3) : 1
        var bytes = (0 ..< count).flatMap { _ in Array(httpMessage(&random).utf8) }
        if random.chance(25) {
            bytes.removeLast(random.below(bytes.count))
        }
        if random.chance(30) {
            change(&bytes, &random)
        }
        return bytes
    }

    /// One message: a first line, headers and sometimes content, in random pieces that each rule of what is hidden
    /// looks for. Most say how long their content is, and a few of those say it wrong.
    private static func httpMessage(_ random: inout SeededGenerator) -> String {
        let lineEnd = random.chance(90) ? "\r\n" : "\n"
        var message = ""
        if random.chance(60) {
            message = "\(pick(["GET", "POST", "CONNECT", "M-SEARCH"], &random)) \(address(&random)) HTTP/1.1"
        } else {
            let status = [100, 101, 200, 204, 302, 304, 404][random.below(7)]
            let reason = pick([" OK", " Not Found", " ", "", " " + address(&random)], &random)
            message = "HTTP/1.\(random.below(2)) \(status)\(reason)"
        }
        message += lineEnd
        for _ in 0 ..< (random.chance(3) ? 150 : random.below(6)) {
            let name = pick([
                "Host", "Accept", "Referer", "Authorization", "Set-Cookie", "X-Api-Key", "X", "Keep-Alive",
                "x-SESSION-id", "X-Forwarded-Host", String(repeating: "k", count: 60 + random.below(9)),
            ], &random)
            message += name + pick([":", ": ", ":\t ", " :"], weights: [30, 60, 9, 1], &random)
            message += random.chance(60)
                ? address(&random) : pick(["", "a b", "?1", "a \t", "a=b; c", "Basic", "bearer a", "basic"], &random)
            while random.chance(20) {
                message += pick(["", " "], &random) + lineEnd + " \t" + address(&random)
            }
            message += lineEnd
        }
        let content = random.chance(40) ? address(&random) : ""
        if random.chance(50) {
            let length = content.utf8.count + (random.chance(10) ? random.below(9) - 4 : 0)
            message += pick(["Content-Length: ", "content-length:"], &random) + "\(length)" + lineEnd
        }
        if random.chance(10) {
            message += "Transfer-Encoding: chunked" + lineEnd
        }
        return message + lineEnd + content
    }

    /// Something like an address, with every character that starts or ends a part of one, some of them escaped.
    private static func address(_ random: inout SeededGenerator) -> String {
        let pieces = [
            "http://", "//", "/", "a", "user:pw", "@", "?", "#", "example.com", ":80", "\"", "<", ">", "é", ";", "=",
            ";session=", "/a;b=c", "&token", "sid", "%", "25", "2F", "%2f", "%3B", "%40", "%253F", "%25%", "s%65cret",
            "%20", "%0A", "%01",
        ]
        return (0 ... random.below(7)).map { _ in pick(pieces, &random) }.joined()
    }

    private static func pick(_ choices: [String], _ random: inout SeededGenerator) -> String {
        choices[random.below(choices.count)]
    }

    /// One of the choices, each as often as its weight in a hundred says.
    private static func pick(_ choices: [String], weights: [Int], _ random: inout SeededGenerator) -> String {
        var left = random.below(100)
        for (choice, weight) in zip(choices, weights) {
            if left < weight {
                return choice
            }
            left -= weight
        }
        return choices[0]
    }
}
