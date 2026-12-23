// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import Testing

/// Seeded random tests of the packet decoders, and packets cut at every byte.
///
/// Each input is made from its own seed, the first seed plus its place in the run, so a failure names the one seed that
/// makes it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number of inputs; to repeat one input,
/// set the seed a failure names and a count of 1. A trap stops the test process, so getting to the end means nothing
/// trapped.
@Suite("Layers: random input")
struct LayerFuzzTests {
    static let defaultCount = 6000

    @Test func `random and changed packets never trap, and every bit of each belongs to one field`() {
        let environment = ProcessInfo.processInfo.environment
        let firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0
        let count = environment["SIGHT_FUZZ_COUNT"].flatMap { Int($0) } ?? Self.defaultCount
        var problems: [String] = []
        var tally = LayerTally()
        for index in 0 ..< count {
            let seed = firstSeed &+ UInt64(index)
            var random = SeededGenerator(state: seed)
            let input = LayerFuzzInput.make(using: &random)
            let length = input.bytes.count + input.missing
            let tree = decode(input.bytes, input.linkType, originalLength: length)
            var found = LayerTreeCheck.problems(of: tree)
            if tree != decode(input.bytes, input.linkType, originalLength: length) {
                found.append("decoded twice, it differs")
            }
            let cut = random.below(input.bytes.count + 1)
            found += LayerCut.problems(at: cut, of: tree, length: length, input.linkType)
            problems += found.map { "seed \(seed): \($0)" }
            tally.count(tree, input.origin)
        }
        print("Packet layers: \(count) inputs from seed \(firstSeed)\n\(tally.report)")
        #expect(problems.isEmpty, "\(problems.count) problems, the first: \(problems.prefix(5))")
        guard count >= Self.defaultCount else { return }
        #expect(tally.shareToTransport(.changed) > 0.4, "too few changed packets reach a transport")
        for outcome in LayerTally.wanted {
            #expect(tally.outcomes[outcome, default: 0] > 0, "no layer was \(outcome)")
        }
    }

    /// Valid packets of every kind the decoders read.
    static let samples = (IPv4ReaderTests.carried + ICMPReaderTests.messages).map { $0.framed(0x0800) }
        + (IPv6ReaderTests.carried + ICMPReaderTests.messages6).map { $0.framed(0x86DD) } + [
            PacketCase("ARP", Packet.arp(), "arp").framed(0x0806),
            PacketCase("a tagged segment with options", Packet.ethernet(
                0x0800,
                Packet.ipv4(
                    6,
                    Packet.tcp([1, 2, 3], options: hex("020405b4 0101 080a 00000001 00000002")),
                    options: hex("07 07 04 c0000201 00")
                ),
                tags: [hex("8100 0001")]
            ), "ethernet, ipv4, tcp, data (noDecoder)"),
        ] + (DHCPReaderTests.messages + HTTPReaderTests.messages + HTTPFramingTests.segments)
        .map { $0.framed(0x0800) }

    @Test(arguments: samples)
    func `a packet cut at any byte is the same packet as far as it goes, and not malformed`(_ sample: PacketCase) {
        let whole = decode(sample.packet)
        #expect(whole.summary == sample.summary)
        for count in 0 ... sample.packet.count {
            let problems = LayerCut.problems(at: count, of: whole, length: sample.packet.count, .ethernet)
            #expect(problems.isEmpty)
        }
    }

    @Test(arguments: samples)
    func `a packet that ends at any byte never gives a field outside it`(_ sample: PacketCase) {
        for count in 0 ... sample.packet.count {
            let problems = LayerTreeCheck.problems(of: decode(Array(sample.packet.prefix(count))))
            #expect(problems.isEmpty, "ending at \(count)")
        }
    }
}

/// Compares a packet of which a capture kept only the start with the whole of it.
enum LayerCut {
    /// Decodes the first `count` bytes of a packet as a capture that kept only those, and compares the tree with the
    /// whole packet's: the same layers as far as they go, each as it was or cut short, and no field the whole does not
    /// have.
    static func problems(at count: Int, of whole: LayerTree, length: Int, _ linkType: PcapngLinkType) -> [String] {
        let tree = decode(Array(whole.bytes.untrusted.prefix(count)), linkType, originalLength: length)
        var problems = LayerTreeCheck.problems(of: tree)
        // Of a raw packet with no bytes kept, nothing says which version it is.
        if linkType != .raw || count > 0 {
            problems += differences(tree, whole)
        }
        return problems.map { "cut at \(count): \($0)" }
    }

    private static func differences(_ cut: LayerTree, _ whole: LayerTree) -> [String] {
        let wholeLayers = whole.everyLayer
        let end = endOfComparison(cut, whole)
        let layers = cut.everyLayer.filter { $0.range.lowerBound < end }
        guard layers.count <= wholeLayers.count else {
            return ["\(layers.count) layers, not \(wholeLayers.count) or fewer"]
        }
        let hasMostMessages = wholeLayers.count { $0.kind == .http } == LayerLimits.messages
        var differences: [String] = []
        for (layer, wholeLayer) in zip(layers, wholeLayers) {
            let isSame = layer.kind == wholeLayer.kind
                && (layer.condition == wholeLayer.condition || layer.condition == .cutShort)
            // Only the end of its first line says that a segment is HTTP. Before it, the start of a method does not say
            // so, and a whole method does, though the line may turn out to be something else. Nor do bytes that do not
            // say so yet say that they are one message too many.
            let isMessage = wholeLayer.kind == .http
                || hasMostMessages && wholeLayer.condition == .notDecoded(.limit)
            let isUnsaid = layer.condition == .notDecoded(.noDecoder) && isMessage
                || layer.kind == .http && layer.condition == .cutShort && wholeLayer.kind == .data
            if !isSame, !isUnsaid {
                differences.append("\(LayerTally.outcome(layer)) was \(LayerTally.outcome(wholeLayer))")
            }
        }
        // Fields that take whatever bytes are left are shorter in the cut packet.
        let rests: Set<LayerFieldName> = [
            .trailer, .undecoded, .icmpv6(.optionsNotRead), .dhcp(.optionPadding), .dhcp(.optionsNotRead),
            .http(.headersNotRead),
        ]
        let leaves = Set(whole.everyLeaf)
        // Whether the value of the last header goes on, and has an at sign there, only the next line says.
        let last = layers.last { $0.kind == .http }?.fields.last { $0.name == .http(.header) }
        let values: Set<LayerFieldName> = [.http(.headerValue), .http(.userInformation)]
        for leaf in cut.everyLeaf
            where leaf.range.lowerBound < end && !rests.contains(leaf.name) && !leaves.contains(leaf)
        {
            let isInLast = values.contains(leaf.name) && last?.range.contains(leaf.range) == true
            if !isInLast, !isUnsettled(leaf, in: whole) {
                differences.append("\(leaf.name) at \(leaf.range) is not in the whole")
            }
        }
        return differences
    }

    /// Where content starts in the cut packet that is a message in the whole one, or past every byte when there is
    /// none. Before its first line's end, nothing says that it is one, and it ends where content would. What comes
    /// after that is no part of the whole packet's tree.
    private static func endOfComparison(_ cut: LayerTree, _ whole: LayerTree) -> Int {
        let messages = Set(whole.everyLayer.filter { $0.kind == .http }.map(\.range.lowerBound))
        let isContent: [LayerCondition] = [.notDecoded(.messageBody), .notDecoded(.messageRest)]
        let first = cut.everyLayer.first {
            isContent.contains($0.condition) && messages.contains($0.range.lowerBound)
        }
        return first?.range.lowerBound ?? .max
    }

    /// Whether a field of a cut message is one that only bytes after the cut settle.
    ///
    /// In a DHCP message the options say what the name fields before them hold, and options there take some of the
    /// packet's share; an option that comes again is a part of one value; and an option of a wrong length is malformed
    /// only when no other part of it can follow. In HTTP a first line that starts with a method may not be one.
    private static func isUnsettled(_ leaf: LayerField, in whole: LayerTree) -> Bool {
        switch leaf.name {
        case .dhcp(.serverName), .dhcp(.bootFile):
            return leaf.value == .hidden
        case .dhcp:
            let ends: Set<LayerFieldName> = [.undecoded, .dhcp(.optionData), .dhcp(.optionsNotRead)]
            return whole.everyLeaf.contains { ends.contains($0.name) && $0.range.contains(leaf.range) }
        case .http(.method), .http(.separator):
            return whole.everyLayer.contains {
                $0.condition == .notDecoded(.noDecoder) && $0.range.contains(leaf.range)
            }
        default:
            return false
        }
    }
}

/// What a run of random packets reached.
struct LayerTally {
    var outcomes: [String: Int] = [:]
    private var inputs: [LayerFuzzInput.Origin: Int] = [:]
    private var toTransport: [LayerFuzzInput.Origin: Int] = [:]
    private var mostLeaves = 0

    /// What a run of the default length must reach at least once: each protocol whole and cut short, each way a layer
    /// can be malformed, and each reason not to decode, but for the link type, which the inputs do not vary.
    static var wanted: [String] {
        LayerKind.allCases.filter { $0 != .data }.flatMap { ["\($0.rawValue)", "\($0.rawValue) cutShort"] }
            + LayerMalformation.allCases.map { "malformed.\($0.rawValue)" }
            + LayerNotDecodedReason.allCases.filter { $0 != .linkType }.map { "notDecoded.\($0.rawValue)" }
    }

    /// The tally's name for how a layer turned out.
    static func outcome(_ layer: Layer) -> String {
        switch layer.condition {
        case .decoded: layer.kind.rawValue
        case .cutShort: "\(layer.kind.rawValue) cutShort"
        case let .malformed(reason): "malformed.\(reason.rawValue)"
        case let .notDecoded(reason): "notDecoded.\(reason.rawValue)"
        }
    }

    mutating func count(_ tree: LayerTree, _ origin: LayerFuzzInput.Origin) {
        let layers = tree.everyLayer
        for layer in layers {
            outcomes[Self.outcome(layer), default: 0] += 1
        }
        inputs[origin, default: 0] += 1
        if layers.contains(where: { [.tcp, .udp, .icmp, .icmpv6].contains($0.kind) }) {
            toTransport[origin, default: 0] += 1
        }
        mostLeaves = max(mostLeaves, tree.everyLeaf.count)
    }

    /// The share of these inputs whose layers reach TCP, UDP or ICMP.
    func shareToTransport(_ origin: LayerFuzzInput.Origin) -> Double {
        Double(toTransport[origin, default: 0]) / Double(max(inputs[origin, default: 0], 1))
    }

    var report: String {
        let shares = LayerFuzzInput.Origin.allCases.map { origin in
            "\(inputs[origin, default: 0]) \(origin.rawValue), \(String(format: "%.3f", shareToTransport(origin)))"
        }
        return """
        Inputs, and the share that reaches TCP, UDP or ICMP: \(shares.joined(separator: "; ")). At most \(mostLeaves) \
        fields
        Outcomes: \(outcomes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        """
    }
}
