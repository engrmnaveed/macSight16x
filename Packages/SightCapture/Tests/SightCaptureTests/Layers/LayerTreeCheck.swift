// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore

/// Checks what must hold for the tree of any bytes: every bit of the packet belongs to exactly one field without parts
/// or one layer of bytes not decoded, in order; every value is what its bits say; a layer that stopped carries nothing;
/// and nothing passes the limits.
struct LayerTreeCheck {
    let tree: LayerTree
    private(set) var problems: [String] = []
    private var options = 0

    /// The problems of a tree, none when it is right.
    static func problems(of tree: LayerTree) -> [String] {
        var check = LayerTreeCheck(tree: tree)
        check.run()
        return check.problems
    }

    private mutating func run() {
        let whole = 0 ..< tree.bytes.count * 8
        requireTiles(tree.layers.map { Self.bits($0.range) }, whole, "the packet")
        let missing = tree.missingBytes
        for layer in tree.layers {
            check(layer, depth: 1)
            // What an outermost layer misses, the capture did not keep.
            guard case let .known(count) = layer.missingBytes else {
                problems.append("\(layer.kind.rawValue), with nothing around it, does not know what it misses")
                continue
            }
            require(count <= missing, "\(layer.kind.rawValue) misses \(count) bytes, and the packet \(missing)")
        }
        let count = options
        require(count <= LayerLimits.options, "\(count) options")
        let messages = tree.everyLayer.filter { $0.kind == .http }
        require(messages.count <= LayerLimits.messages, "\(messages.count) HTTP messages")
        let lines = messages.flatMap { $0.everyPart(.http(.header)) }.flatMap(\.parts).count {
            $0.name == .http(.lineEnd)
        }
        require(lines <= LayerLimits.headerLines, "\(lines) lines of headers")
        // Fifteen layers of 11 fields and sixteen headers of 6; sixteen HTTP messages of 9 fields and 128 lines of 5,
        // which is more than a DHCP message of 27 fields and 256 values; and 256 options of 10.
        let leaves = tree.everyLeaf.count
        require(leaves <= 4949, "\(leaves) fields")
    }

    private mutating func require(_ condition: Bool, _ problem: @autoclosure () -> String) {
        if !condition {
            problems.append(problem())
        }
    }

    private static func bits(_ range: Range<Int>) -> Range<Int> {
        range.lowerBound * 8 ..< range.upperBound * 8
    }

    /// The bits of the packet a field is.
    private static func bits(_ field: LayerField) -> Range<Int> {
        guard let bits = field.bits else { return bits(field.range) }
        let start = field.range.lowerBound * 8
        return start + bits.lowerBound ..< start + bits.upperBound
    }

    /// Requires that `parts` follow one another with no gap and no overlap, from the start of `whole` to its end.
    private mutating func requireTiles(_ parts: [Range<Int>], _ whole: Range<Int>, _ name: String) {
        var next = whole.lowerBound
        for part in parts {
            require(part.lowerBound == next, "\(name): a part starts at bit \(part.lowerBound), not \(next)")
            next = part.upperBound
        }
        require(next == whole.upperBound, "\(name): the parts end at bit \(next), not \(whole.upperBound)")
    }

    private mutating func check(_ layer: Layer, depth: Int) {
        let name = layer.kind.rawValue
        if case let .known(count) = layer.missingBytes {
            require(count >= 0, "\(name) misses \(count) bytes")
        }
        if layer.kind == .data {
            require(layer.fields.isEmpty && layer.carried.isEmpty, "data with fields or layers")
            // Of a packet of which nothing was kept, it says only how much is missing.
            require(!layer.range.isEmpty || tree.bytes.isEmpty, "data with no bytes")
            guard case .notDecoded = layer.condition else {
                problems.append("data that is \(layer.condition)")
                return
            }
            return
        }
        require(depth <= LayerLimits.depth, "\(name) at depth \(depth)")
        checkCondition(layer)
        checkCounts(layer)
        let parts = layer.fields.map(Self.bits) + layer.carried.map { Self.bits($0.range) }
        // An empty layer (a protocol named by the one before, of which nothing is here) sorts before what follows it.
        let ordered = parts.sorted { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }
        requireTiles(ordered, Self.bits(layer.range), name)
        require(
            layer.fields.map { Self.bits($0).lowerBound } == layer.fields.map { Self.bits($0).lowerBound }.sorted(),
            "\(name): the fields are out of order"
        )
        for field in layer.fields {
            check(field, in: layer.kind)
        }
        for carried in layer.carried {
            check(carried, depth: depth + 1)
        }
    }

    private mutating func checkCondition(_ layer: Layer) {
        let name = layer.kind.rawValue
        let last = layer.fields.last?.name
        let marks = layer.fields.count { $0.name == .trailer || $0.name == .undecoded }
        require(marks <= 1 && (marks == 0 || last == .trailer || last == .undecoded), "\(name): a mark not at the end")
        switch layer.condition {
        case .decoded:
            require(last != .undecoded, "\(name) is decoded and has undecoded bytes")
        case .cutShort:
            require(last != .trailer && layer.carried.isEmpty, "\(name) is cut short and goes on")
            // An IPv6 header chain may go on in the packet's next fragment, though this fragment is whole.
            let hasMore = layer.fields.contains { $0.first(.ipv6(.moreFragments))?.value == .flag(true) }
            require(layer.missingBytes != .known(0) || hasMore, "\(name) is cut short and misses nothing")
        case .malformed:
            require(last != .trailer && layer.carried.isEmpty, "\(name) is malformed and goes on")
        case .notDecoded:
            problems.append("\(name) is not decoded")
        }
    }

    /// The limits on the headers, tags and values of one layer.
    private mutating func checkCounts(_ layer: Layer) {
        if layer.kind == .dhcp {
            problems += DHCPLayerCheck.problems(of: layer, in: tree)
        }
        if layer.kind == .http {
            problems += HTTPLayerCheck.problems(of: layer, in: tree)
        }
        require(layer.carried.count <= 1 || layer.kind == .tcp, "\(layer.kind.rawValue) carries several layers")
        let headers: Set<LayerFieldName> = [
            .ipv6(.hopByHopOptions), .ipv6(.destinationOptions), .ipv6(.routing), .ipv6(.fragment),
            .ipv6(.authentication),
        ]
        let count = layer.fields.count { headers.contains($0.name) }
        require(count <= LayerLimits.extensionHeaders, "\(count) extension headers")
        let tags = layer.fields.count { $0.name == .ethernet(.tag) }
        require(tags <= LayerLimits.vlanTags, "\(tags) tags")
    }

    private mutating func check(_ field: LayerField, in kind: LayerKind) {
        let (owner, short) = field.name.parts
        let name = "\(kind.rawValue).\(short)"
        require(owner == nil || owner == kind, "\(name) belongs to \(owner?.rawValue ?? "")")
        require(!field.range.isEmpty, "\(name) has no bytes")
        if let bits = field.bits {
            require(
                !bits.isEmpty && bits.lowerBound < 8 && bits.upperBound > (field.range.count - 1) * 8
                    && bits.upperBound <= field.range.count * 8,
                "\(name): bits \(bits) of \(field.range)"
            )
        }
        if short == "option" {
            options += 1
        }
        checkValue(field, name)
        if field.value == .group {
            require(!field.parts.isEmpty, "\(name) is a group of nothing")
            requireTiles(field.parts.map(Self.bits), Self.bits(field), name)
            for part in field.parts {
                check(part, in: kind)
            }
        } else {
            require(field.parts.isEmpty, "\(name) has parts and a value")
        }
    }

    /// Requires that a field's value is what the tree's bytes hold at its place.
    private mutating func checkValue(_ field: LayerField, _ name: String) {
        let place = Self.bits(field)
        guard place.lowerBound >= 0, place.upperBound <= tree.bytes.count * 8 else {
            problems.append("\(name) is outside the packet")
            return
        }
        let bytes = tree.bytes.untrusted
        switch field.value {
        case .number, .size, .flag:
            var number: UInt64 = 0
            for bit in place {
                number = number << 1 | UInt64(bytes[bit / 8] >> UInt8(7 - bit % 8) & 1)
            }
            require(place.count <= 64 && field.value.written == number, "\(name) is not \(number)")
        case let .address(address):
            require(address.octets == Array(tree.untrusted(field.range)), "\(name) is another address")
        case let .hardwareAddress(address):
            require(address.octets == Array(tree.untrusted(field.range)), "\(name) is another hardware address")
        case let .text(text):
            require(Self.isText(text, of: tree.untrusted(field.range)), "\(name) is another text")
        case .bytes, .hidden, .group:
            break
        }
    }

    /// Whether text is what these bytes say, whole or cut to the most an `ObservedString` holds.
    private static func isText(_ text: ObservedString, of bytes: ArraySlice<UInt8>) -> Bool {
        // Not UTF-8 is mended, not refused.
        // swiftlint:disable:next optional_data_string_conversion
        let whole = String(decoding: bytes, as: UTF8.self)
        guard whole.utf8.count > ObservedString.byteLimit else { return text == ObservedString(whole) }
        let size = text.untrusted.utf8.count
        return text.isTruncated && size > ObservedString.byteLimit - 4 && whole.utf8.starts(with: text.untrusted.utf8)
    }
}
