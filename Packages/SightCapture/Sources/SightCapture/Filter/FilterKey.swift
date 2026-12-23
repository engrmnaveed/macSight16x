// SPDX-License-Identifier: Apache-2.0

/// A key, the word a term starts with before its colon (`host:`). Written in any ASCII case, printed as its raw value.
public enum FilterKey: String, Sendable, Hashable, CaseIterable {
    /// Who made the connection or packet: the actor's shown name or registry identifier.
    case actor
    /// The process's name.
    case process
    /// The process number.
    case pid
    /// The agent session's project name.
    case session
    /// The remote host's name.
    case host
    /// The remote address, or a prefix of addresses.
    case address
    /// The remote port.
    case port
    /// The direction: `out` or `in`.
    case dir
    /// A protocol at any layer.
    case `protocol`
    /// The TLS version seen, or `none`.
    case tls
    /// The verdict the row shows.
    case verdict
    /// The words of the rule that gave the verdict.
    case rule
    /// Bytes sent.
    case sent
    /// Bytes received.
    case received
    /// Bytes sent and received together.
    case bytes
    /// How long the connection lasted, or has lasted so far.
    case duration
    /// A packet's length on the wire.
    case length
    /// Whether the thing another key reads is there, named by that key: `has:session` for a connection in a session.
    case has

    /// The subjects the key belongs to.
    public var subjects: Set<FilterSubject> {
        switch self {
        case .length: [.packets]
        case .tls, .verdict, .rule, .sent, .received, .bytes, .duration: [.connections]
        default: [.connections, .packets]
        }
    }

    /// Whether the key takes `<`, `<=`, `>` and `>=` after its colon, as well as equality.
    public var isOrdered: Bool {
        switch self {
        case .port, .tls, .sent, .received, .bytes, .duration, .length: true
        default: false
        }
    }
}

extension FilterKey {
    /// The key named by ASCII letters in any case, or `nil`. Only ASCII capitals are folded, so the Kelvin sign is
    /// never the letter `k`.
    init?(named scalars: some Collection<Unicode.Scalar>) {
        // No key is longer than eight letters; a longer word is not looked at.
        guard scalars.count <= 8, let key = FilterScalars.named(scalars, in: Self.allCases, name: \.rawValue) else {
            return nil
        }
        self = key
    }

    /// Names a person may write for a key, with the key they mean: the B5 frame's `version:` is `tls:`.
    static let otherNames: [(String, FilterKey)] = [("version", .tls)]

    /// The key of `subject` a mistyped name most likely means: the closest name by edits (a letter added, taken out,
    /// changed, or two beside each other swapped), within one edit for a name of four letters or fewer and two for a
    /// longer one. `nil` when no name is that close, or the word is longer than 16 letters. A key that does not belong
    /// to the subject is never suggested, however close: the hint would lead to a second refusal. Nor is another in its
    /// place when that key's name is strictly closer: `lenth` for connections means `length`, and `sent:5`, two edits
    /// away, would be accepted and mean something else.
    static func suggestion(for scalars: some Collection<Unicode.Scalar>, subject: FilterSubject) -> FilterKey? {
        guard scalars.count <= 16, let typed = FilterScalars.asciiFoldedBytes(scalars) else { return nil }
        let allowed = typed.count <= 4 ? 1 : 2
        var best: (distance: Int, key: FilterKey)?
        var closestOfOtherSubject = Int.max
        for (name, key) in allCases.map({ ($0.rawValue, $0) }) + otherNames {
            let distance = editDistance(typed, Array(name.utf8))
            if !key.subjects.contains(subject) {
                closestOfOtherSubject = min(closestOfOtherSubject, distance)
            } else if distance <= allowed, distance < (best?.distance ?? Int.max) {
                best = (distance, key)
            }
        }
        guard let best, best.distance <= closestOfOtherSubject else { return nil }
        return best.key
    }

    /// The optimal string alignment distance between two short ASCII words: insertions, deletions, substitutions and
    /// swaps of two neighbours, each costing one. Both words are at most 16 bytes here, so it is at most 289 steps.
    static func editDistance(_ first: [UInt8], _ second: [UInt8]) -> Int {
        let width = second.count + 1
        var table = [Int](repeating: 0, count: (first.count + 1) * width)
        for row in 0 ... first.count {
            table[row * width] = row
        }
        for column in 0 ... second.count {
            table[column] = column
        }
        for row in stride(from: 1, through: first.count, by: 1) {
            for column in stride(from: 1, through: second.count, by: 1) {
                let cost = first[row - 1] == second[column - 1] ? 0 : 1
                var value = min(
                    table[(row - 1) * width + column] + 1,
                    table[row * width + column - 1] + 1,
                    table[(row - 1) * width + column - 1] + cost
                )
                if row > 1, column > 1, first[row - 1] == second[column - 2], first[row - 2] == second[column - 1] {
                    value = min(value, table[(row - 2) * width + column - 2] + 1)
                }
                table[row * width + column] = value
            }
        }
        return table[first.count * width + second.count]
    }
}
