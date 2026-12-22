// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// A tree that is printed, interpolated or dumped says how the packet is built and nothing of what it holds: no
/// address, no port, no byte.
@Suite("Layers: descriptions")
struct LayerDescriptionTests {
    static let tree = decode(Packet.ethernet(
        0x0800,
        Packet.ipv4(6, Packet.tcp([0x41, 0x42], options: hex("020405b4")))
    ))

    /// Every way there is to turn a value into text without asking for its parts.
    static func texts(_ value: some Any) -> [String] {
        var dumped = ""
        dump(value, to: &dumped)
        return ["\(value)", String(reflecting: value), dumped]
    }

    /// The addresses, ports and numbers in `tree`, as anything might write them.
    static let contents = [
        "192", "198", "0, 2, 10", "c0", "49152", "443", "287454020", "1432778632", "1460", "4096", "48879", "00:00:5e",
        "5e", "5E", "65, 66", "3221225994",
    ]

    @Test func `a tree and its layers print no value of the packet's`() {
        // The numbers are really there to be found.
        #expect(Self.tree.outline.contains("192.0.2.10") && Self.tree.outline.contains("49152"))
        for text in Self.texts(Self.tree) + Self.tree.everyLayer.flatMap(Self.texts) {
            for content in Self.contents {
                #expect(!text.contains(content), "\(content)")
            }
        }
    }

    @Test func `a field prints its name, its place and what kind of value it has`() throws {
        let source = try #require(Self.tree.layer(.ipv4)?.field(.ipv4(.source)))
        for text in Self.texts(source) {
            #expect(text.contains("source"))
            #expect(text.contains("26"))
            #expect(text.contains("<address>"))
        }
    }

    @Test(arguments: zip([
        LayerFieldValue.number(1), .size(bytes: 8, written: 2), .flag(true), .address(.ipv4(192, 0, 2, 1)),
        .hardwareAddress(HardwareAddress(value: 0x5E00_5301)), .text(ObservedString("studio")), .bytes, .hidden, .group,
    ], [
        "<number>", "<size>", "<flag>", "<address>", "<hardware address>", "<text>", "<bytes>", "<hidden>", "<group>",
    ]))
    func `a value prints what kind it is`(value: LayerFieldValue, text: String) {
        #expect(Self.texts(value) == [text, text, "- \(text)\n"])
    }

    @Test func `a hardware address prints that it is one`() {
        let address = HardwareAddress(value: 0x5E00_5301)
        #expect(Self.texts(address) == ["<hardware address>", "<hardware address>", "- <hardware address>\n"])
        #expect(address.text == "00:00:5e:00:53:01")
    }
}
