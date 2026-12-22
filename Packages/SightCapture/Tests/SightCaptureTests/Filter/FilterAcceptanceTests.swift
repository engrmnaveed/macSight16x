// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// Which text is a filter and which is refused, held to a record of the parser before M4-12. A change to the errors,
/// their positions or their hints must leave it alone; only a change to the language itself may change it, and then the
/// record is taken again. It says only whether a text is accepted: the table tests hold what an accepted text means.
@Suite(.timeLimit(.minutes(2)))
struct FilterAcceptanceTests {
    /// One answer after another, accepted or refused: how many were accepted, and a digest of which.
    struct Tally {
        var accepted = 0
        /// FNV-1a over one byte for each answer, in order.
        var digest: UInt64 = 0xCBF2_9CE4_8422_2325

        mutating func add(_ isAccepted: Bool) {
            accepted += isAccepted ? 1 : 0
            digest = (digest ^ (isAccepted ? 1 : 0)) &* 0x100_0000_01B3
        }
    }

    /// What parsing each of some texts gives for each subject, and for both in turn.
    struct Answers {
        var connections = Tally()
        var packets = Tally()
        var both = Tally()

        init(_ texts: some Sequence<String>) {
            for text in texts {
                let isForConnections = parseError(text) == nil
                let isForPackets = parseError(text, for: .packets) == nil
                connections.add(isForConnections)
                packets.add(isForPackets)
                both.add(isForConnections)
                both.add(isForPackets)
            }
        }
    }

    // MARK: One term of each key

    /// What was accepted of one key's terms.
    struct Record: CustomTestStringConvertible, Sendable {
        let key: FilterKey
        /// Values for the key: the first it reads for every subject it belongs to.
        let values: [String]
        /// How many of the terms were accepted for connections. Some always are: `actor x` is two words.
        let connections: Int
        /// How many were accepted for packets.
        let packets: Int
        let digest: UInt64

        init(_ key: FilterKey, _ values: [String], _ connections: Int, _ packets: Int, _ digest: UInt64) {
            self.key = key
            self.values = values
            self.connections = connections
            self.packets = packets
            self.digest = digest
        }

        var testDescription: String {
            key.rawValue
        }
    }

    static let records: [Record] = [
        Record(.actor, ["Claude", "\"a b\"", "Cl*"], 109, 109, 0x1158_7693_1427_5537),
        Record(.process, ["node", "\"a b\"", "n*"], 109, 109, 0x1158_7693_1427_5537),
        Record(.pid, ["47102", "0"], 83, 83, 0xEF09_1F27_CD1D_B453),
        Record(.session, ["web", "\"a b\"", "*b"], 109, 109, 0x1158_7693_1427_5537),
        Record(.host, ["a.com", "*.a.com", "\"a b\"", "a*"], 101, 101, 0x9F42_8C77_C5AD_0457),
        Record(.address, ["1.2.3.4", "1.2.3.0/24", "::1"], 87, 87, 0xEC10_457C_508F_52EB),
        Record(.port, ["443", "65536"], 99, 99, 0x68B4_93E4_31C3_E433),
        Record(.dir, ["out", "IN"], 83, 83, 0x87A6_BD69_4294_22D3),
        Record(.protocol, ["tcp", "DNS"], 83, 83, 0x87A6_BD69_4294_22D3),
        Record(.tls, ["1.3", "none"], 91, 75, 0x16DD_D95E_FBB0_0FC3),
        Record(.verdict, ["held", "in-scope"], 83, 75, 0x4FB6_EC8D_E8E7_45B3),
        Record(.rule, ["new", "\"a b\"", "n*"], 109, 67, 0xCB78_E04C_648E_0F9B),
        Record(.sent, ["1MB", "1.5", "1.5kb"], 126, 87, 0x985F_3E8F_B09E_7BE6),
        Record(.received, ["1MB", "1.5", "1.5kb"], 126, 87, 0x985F_3E8F_B09E_7BE6),
        Record(.bytes, ["1MB", "1.5", "1.5kb"], 126, 87, 0x985F_3E8F_B09E_7BE6),
        Record(.duration, ["3s", "1.5", "1.5min"], 117, 87, 0x4FCF_8347_1C5D_8803),
        Record(.length, ["1MB", "1.5", "1.5kb"], 87, 126, 0xCB5E_2FD0_4E8D_EC9C),
        Record(.has, ["host", "tls", "length"], 95, 95, 0xE01F_8334_D7E4_8CD3),
    ]

    /// Every term of a key these lists can write: with a space or none between its parts, the colon, `=` or nothing
    /// after the key, a relation, a value of the key's own or one of any key's, and what comes after the value.
    static func terms(_ record: Record) -> [String] {
        var terms: [String] = []
        for sign in [":", " :", ": ", " : ", "=", " = ", "", " "] {
            for relation in ["", ">", "> ", "<=", "= "] {
                for value in record.values + ["", "5", "x", "*", "\"x\"", "or"] {
                    for tail in ["", " KB", "KB", " s", "s", " x", ")"] {
                        terms.append(record.key.rawValue + sign + relation + value + tail)
                    }
                }
            }
        }
        return terms
    }

    @Test(arguments: records)
    func `one term of a key is accepted or refused as on record`(_ record: Record) {
        let answers = Answers(Self.terms(record))
        #expect(answers.connections.accepted == record.connections)
        #expect(answers.packets.accepted == record.packets)
        #expect(answers.both.digest == record.digest)
    }

    @Test func `the record holds every key, with a value it reads where it belongs`() {
        #expect(Self.records.map(\.key) == FilterKey.allCases)
        for record in Self.records {
            for subject in FilterSubject.allCases {
                let isRead = parseError(record.key.rawValue + ":" + record.values[0], for: subject) == nil
                #expect(isRead == record.key.subjects.contains(subject), "\(record.key), \(subject)")
            }
        }
    }

    // MARK: Two terms, their parts put together at random

    /// The parts of a term in the order they are written, each with the choices for it, some of them wrong and some
    /// nothing at all: key, space, colon, space, relation, space, value, space, unit or word. All ASCII, so no Unicode
    /// table changes the record. Kept apart from the lists other tests share: a change here changes the record though
    /// the language is the same.
    static let parts: [[String]] = [
        ["actor", "process", "pid", "session", "host", "address", "port", "dir", "protocol", "tls", "verdict"]
            + ["rule", "sent", "received", "bytes", "duration", "length", "has", "lenght", "x", ""],
        Array(repeating: "", count: 9) + [" "],
        Array(repeating: ":", count: 12) + ["=", "::", ""],
        Array(repeating: "", count: 10) + [" ", "\t"],
        ["", "", "", "", "", "", ">", "<", ">=", "<=", "=", ">>"],
        Array(repeating: "", count: 9) + [" "],
        ["1", "5", "443", "9", "1.5", "1.25", "1.3", "1KB", "5s", "held", "\"x\"", "x", "a*"]
            + ["1.2.3.4", "out", "tcp", "host", "...", ".", "1.", ".5", "1.2345", "1.2.3", "*", ""],
        ["", "", "", "", " ", " \n"],
        ["", "", "", "", "KB", "mb", "B", "ms", "s", "min", "x", "and", ".", ")"],
    ]

    /// What stands between two terms.
    static let joins = [" ", " ", " and ", " or ", " not ", "\n", " (", ") ", ""]

    static let seeds: Range<UInt64> = 0 ..< 40000

    /// One term or two.
    static func input(seed: UInt64) -> String {
        var random = SeededGenerator(state: seed)
        var input = random.pick(["", "", "", "(", "not "])
        for index in 0 ... random.below(2) {
            if index > 0 {
                input += random.pick(joins)
            }
            for choices in parts {
                input += random.pick(choices)
            }
        }
        return input
    }

    @Test func `the same text is accepted and the same text refused`() {
        let answers = Answers(Self.seeds.lazy.map(Self.input))
        #expect(answers.connections.accepted == 1630)
        #expect(answers.packets.accepted == 1276)
        #expect(answers.both.digest == 0x041B_5354_7934_AC01)
    }
}
