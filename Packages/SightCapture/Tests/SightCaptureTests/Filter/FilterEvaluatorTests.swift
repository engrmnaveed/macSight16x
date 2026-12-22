// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// What a filter says of a record: every key against a fact that fits, one that does not, and one that is not known,
/// and how `not`, `and` and `or` join three answers.
@Suite(.timeLimit(.minutes(2)))
struct FilterEvaluatorTests {
    /// Terms of the sample connection, which is known in full.
    static let known: [(String, FilterAnswer)] = [
        // Names: a value in quotes is exact, one without folds ASCII capitals.
        ("actor:\"Claude Code\"", .yes), ("actor:\"claude code\"", .no), ("actor:claude*", .yes), ("actor:claude", .no),
        ("actor:claude-code", .yes), ("actor:CLAUDE-CODE", .yes), ("actor:\"claude-code\"", .yes),
        ("actor:\"Claude-Code\"", .no), ("actor:*code", .yes), ("actor:*x*", .no),
        ("process:node", .yes), ("process:Node", .yes), ("process:\"Node\"", .no), ("process:nod", .no),
        ("process:no*", .yes), ("process:*de", .yes), ("process:n*e", .yes), ("process:no*ode", .no),
        ("session:acme-api", .yes), ("session:acme*", .yes), ("session:acme", .no),
        ("rule:\"Work scope\"", .yes), ("rule:work*", .yes), ("rule:home", .no),
        ("pid:47102", .yes), ("pid:47103", .no),
        // Hosts: the host rule, quoted or not. The record's name is API.example.com with a final dot.
        ("host:api.example.com", .yes), ("host:API.Example.com.", .yes), ("host:example.com", .no),
        ("host:*.example.com", .yes), ("host:*.api.example.com", .yes), ("host:*.com", .yes),
        ("host:*.ample.com", .no), ("host:*.x.api.example.com", .no), ("host:\"api.example.com\"", .yes),
        ("host:\"API.EXAMPLE.COM\"", .yes), ("host:\"example.com\"", .no), ("host:\"*.example.com\"", .no),
        ("host:\"api example\"", .no),
        // Addresses and ports are the other end's.
        ("address:203.0.113.7", .yes), ("address:203.0.113.8", .no), ("address:203.0.113.0/24", .yes),
        ("address:203.0.112.0/23", .yes), ("address:203.0.114.0/23", .no), ("address:0.0.0.0/0", .yes),
        ("address:::ffff:203.0.113.7", .yes), ("address:::ffff:203.0.113.0/120", .yes),
        ("address:::ffff:203.0.114.0/120", .no), ("address:::ffff:0:0/96", .yes), ("address:::/0", .no),
        ("address:192.0.2.10", .no),
        ("port:443", .yes), ("port:80", .no), ("port:50123", .no), ("port:<443", .no), ("port:<=443", .yes),
        ("port:>443", .no), ("port:>=443", .yes), ("port:<444", .yes), ("port:>442", .yes),
        ("dir:out", .yes), ("dir:in", .no),
        ("protocol:tcp", .yes), ("protocol:udp", .no), ("protocol:ipv4", .yes), ("protocol:ipv6", .no),
        ("protocol:tls", .yes), ("protocol:arp", .no), ("protocol:icmp", .no), ("protocol:quic", .no),
        ("tls:1.3", .yes), ("tls:1.2", .no), ("tls:none", .no), ("tls:>1.2", .yes), ("tls:>=1.3", .yes),
        ("tls:<1.3", .no), ("tls:<=1.3", .yes),
        ("verdict:in-scope", .yes), ("verdict:held", .no),
        // Amounts: 1,500 bytes sent, 2,000,000 received, 90 seconds so far.
        ("sent:1500", .yes), ("sent:1.5KB", .yes), ("sent:>1500", .no), ("sent:>=1500", .yes), ("sent:<1501", .yes),
        ("received:2MB", .yes), ("received:<2MB", .no), ("bytes:2001500", .yes), ("bytes:>2MB", .yes),
        ("bytes:>2.1MB", .no),
        ("duration:90s", .yes), ("duration:1.5min", .yes), ("duration:>90s", .no), ("duration:<2min", .yes),
        // Plain text: anywhere in the actor's names, the process's, the session's and the host's.
        ("claude", .yes), ("\"Claude\"", .yes), ("\"claude\"", .yes), ("\"CLAUDE\"", .no), ("\"Code\"", .yes),
        ("ode", .yes), ("acme", .yes), ("example.com", .yes), ("work", .no), ("nothing", .no), ("203.0.113.7", .no),
    ]

    @Test(arguments: known)
    func `a term against a known record`(text: String, expected: FilterAnswer) throws {
        #expect(try answer(text, SampleConnection.facts()) == expected, "\(text)")
    }

    @Test(arguments: known)
    func `not turns a known answer round`(text: String, expected: FilterAnswer) throws {
        #expect(try answer("not (\(text))", SampleConnection.facts()) == (expected == .yes ? .no : .yes), "\(text)")
    }

    /// Every key, against a record of which nothing is known but that it runs over TCP: never yes and never no, and
    /// `not` changes nothing.
    @Test(arguments: [
        "actor:x", "actor:\"x\"", "actor:*x", "process:x", "pid:1", "session:x", "host:x", "host:*.x", "host:\"x y\"",
        "address:203.0.113.7", "address:0.0.0.0/0", "port:443", "port:>=0", "dir:out", "protocol:ipv4",
        "protocol:ipv6", "protocol:tls", "protocol:dns", "tls:1.3", "tls:none", "verdict:held", "rule:x", "sent:0",
        "sent:>=0", "received:<5", "bytes:>1MB", "duration:5s", "x", "\"x\"",
    ])
    func `a term about a fact that is not known is not known`(text: String) throws {
        // The least a sampled record says of its duration is that it is no less than nothing.
        #expect(try answer(text, SampleConnection.unknown) == .notKnown, "\(text)")
        #expect(try answer("not \(text)", SampleConnection.unknown) == .notKnown, "\(text)")
    }

    @Test func `one of an actor's names that fits is enough, and it is no only when neither does`() throws {
        let unnamed = SampleConnection.with { $0.actor = .known(names("node")) }
        #expect(try answer("actor:node", unnamed) == .yes)
        #expect(try answer("actor:claude-code", unnamed) == .no)
        // The shown name was cut; the identifier still answers.
        let long = SampleConnection.with {
            $0.actor = .known(FilterActorNames(shown: cut("Claude"), identifier: ObservedString("claude-code")))
        }
        #expect(try answer("actor:claude-code", long) == .yes)
        #expect(try answer("actor:claude-coder", long) == .notKnown)
        #expect(try answer("actor:node", long) == .no)
    }

    /// A connection known to have no session, rule or TLS answers no, not "not known".
    @Test func `a fact known to be absent is an answer`() throws {
        let plain = SampleConnection.with {
            $0.session = .known(nil)
            $0.rule = .known(nil)
            $0.tls = .known(nil)
        }
        for text in ["session:acme*", "rule:work*", "tls:1.3", "tls:<1.3", "tls:>=1.0", "protocol:tls", "acme"] {
            #expect(try answer(text, plain) == .no, "\(text)")
            #expect(try answer("not \(text)", plain) == .yes, "\(text)")
        }
        #expect(try answer("tls:none", plain) == .yes)
        #expect(try answer("not tls:none", plain) == .no)
    }

    @Test func `a version the language does not name is still compared`() throws {
        let old = SampleConnection.with { $0.tls = .known(.ssl30) }
        #expect(try answer("tls:<1.0", old) == .yes)
        #expect(try answer("tls:1.0", old) == .no)
        #expect(try answer("tls:none", old) == .no)
        let later = SampleConnection.with { $0.tls = .known(TLSProtocolVersion(rawValue: 0x0305)!) }
        #expect(try answer("tls:>1.3", later) == .yes)
    }

    /// Every verdict word fits itself alone, but that stopped covers stopped by you.
    @Test func `a verdict is matched by its own word, and stopped covers stopped by you`() throws {
        for seen in FilterVerdict.allCases {
            let record = SampleConnection.with { $0.verdict = .known(seen) }
            for asked in FilterVerdict.allCases {
                let fits = seen == asked || (asked == .stopped && seen == .stoppedByYou)
                #expect(try answer("verdict:\(asked.rawValue)", record) == (fits ? .yes : .no), "\(seen) \(asked)")
            }
        }
    }

    /// `has:` asks whether the record has something for the key, so it is never "not known".
    @Test func `has says whether the record has a value for a key`() throws {
        let keys = FilterKey.allCases.filter { $0 != .has && $0.subjects.contains(.connections) }
        for key in keys {
            #expect(try answer("has:\(key.rawValue)", SampleConnection.facts()) == .yes, "\(key)")
        }
        // The transport is always known, and so is that some time has passed.
        for key in keys where key != .protocol && key != .duration {
            #expect(try answer("has:\(key.rawValue)", SampleConnection.unknown) == .no, "\(key)")
            #expect(try answer("not has:\(key.rawValue)", SampleConnection.unknown) == .yes, "\(key)")
        }
        #expect(try answer("has:protocol has:duration", SampleConnection.unknown) == .yes)
        // Known to have none: nothing for `session:x` to read. `tls:none` is a value of `tls:`.
        let plain = SampleConnection.with {
            $0.session = .known(nil)
            $0.rule = .known(nil)
            $0.tls = .known(nil)
        }
        #expect(try answer("has:session", plain) == .no)
        #expect(try answer("has:rule", plain) == .no)
        #expect(try answer("has:tls", plain) == .yes)
        // A name that was cut is still a name.
        #expect(try answer("has:host", SampleConnection.with { $0.hostName = .known(cut("a")) }) == .yes)
    }

    @Test func `plain text is not known when a name it was not found in is not known`() throws {
        let hidden = SampleConnection.with { $0.hostName = .unknown(.notCovered) }
        #expect(try answer("claude", hidden) == .yes)
        #expect(try answer("example", hidden) == .notKnown)
        #expect(try answer("not example", hidden) == .notKnown)
        let long = SampleConnection.with { $0.hostName = .known(cut("api.exam")) }
        #expect(try answer("api", long) == .yes)
        #expect(try answer("example", long) == .notKnown)
    }

    /// The empty filter, and three-valued `not`, `and` and `or` over terms whose answers are yes, no and not known.
    @Test func `the parts of a filter join by three-valued logic`() throws {
        let record = SampleConnection.with { $0.pid = .unknown(.notReported) }
        let terms: [(String, FilterAnswer)] = [("process:node", .yes), ("process:x", .no), ("pid:1", .notKnown)]
        for (text, expected) in terms {
            #expect(try answer(text, record) == expected)
        }
        for (left, one) in terms {
            for (right, other) in terms {
                let both: FilterAnswer = one == .no || other == .no ? .no
                    : one == .notKnown || other == .notKnown ? .notKnown : .yes
                let either: FilterAnswer = one == .yes || other == .yes ? .yes
                    : one == .notKnown || other == .notKnown ? .notKnown : .no
                #expect(try answer("\(left) \(right)", record) == both, "\(left) and \(right)")
                #expect(try answer("\(left) or \(right)", record) == either, "\(left) or \(right)")
                #expect(try answer("not (\(left) \(right))", record) == !both, "\(left) and \(right)")
                #expect(try answer("process:node (\(left) or \(right))", record) == either)
                #expect(try answer("process:x or \(left) \(right)", record) == both)
            }
        }
        #expect(try answer("", record) == .yes)
        #expect(try answer("", SampleConnection.unknown) == .yes)
        #expect(!FilterAnswer.yes == .no)
        #expect(!FilterAnswer.no == .yes)
        #expect(!FilterAnswer.notKnown == .notKnown)
    }

    /// The deepest and the longest filters the parser makes.
    @Test func `the deepest filter and the most terms are answered`() throws {
        // Sixteen parentheses, each holding an `or` of an `and`.
        let deep = String(repeating: "x or process:node (", count: 16) + "claude" + String(repeating: ")", count: 16)
        #expect(try answer(deep, SampleConnection.facts()) == .yes)
        let nots = String(repeating: "not ", count: 16) + "claude"
        #expect(try answer(nots, SampleConnection.facts()) == .yes)
        #expect(try answer(String(nots.dropFirst(4)), SampleConnection.facts()) == .no)
        let many = (0 ..< 64).map { "port:\(380 + $0)" }.joined(separator: " or ")
        #expect(try answer(many, SampleConnection.facts()) == .yes)
        #expect(try answer(many.replacing(" or ", with: " "), SampleConnection.facts()) == .no)
    }

    // MARK: Packets

    @Test(arguments: [
        ("host:registry.example.org", FilterAnswer.yes), ("address:203.0.113.7 port:443", .yes), ("dir:in", .yes),
        ("dir:out", .no), ("protocol:tls", .yes), ("protocol:dns", .no), ("protocol:ethernet", .yes),
        ("length:1514", .yes), ("length:>1.5KB", .yes), ("length:<1514", .no), ("actor:x", .notKnown),
        ("registry", .yes), ("nothing", .notKnown), ("has:length", .yes), ("has:actor", .no), ("has:port", .yes),
        ("has:protocol", .yes),
    ])
    func `a packet's facts are read by the same rules`(text: String, expected: FilterAnswer) throws {
        #expect(try answer(text, SamplePacket()) == expected, "\(text)")
    }

    /// With the direction not known, either end may be the far one: an answer is given only when both ends agree.
    @Test func `an end that may be either is answered when both agree`() throws {
        let packet = SamplePacket.with {
            $0.direction = .unknown(.notReported)
            $0.farAddress = .known(.either(.ipv4(203, 0, 113, 7), .ipv4(203, 0, 113, 200)))
            $0.farPort = .known(.either(443, 50123))
        }
        #expect(try answer("address:203.0.113.0/24", packet) == .yes)
        #expect(try answer("address:203.0.113.7", packet) == .notKnown)
        #expect(try answer("address:203.0.113.200", packet) == .notKnown)
        #expect(try answer("address:198.51.100.0/24", packet) == .no)
        #expect(try answer("port:443", packet) == .notKnown)
        #expect(try answer("port:>=443", packet) == .yes)
        #expect(try answer("port:80", packet) == .no)
        #expect(try answer("has:address has:port", packet) == .yes)
    }

    /// An ARP frame has no address or port of the kind these keys read, and a frame cut short may hold more.
    @Test func `a packet with no port says no, and one not read to its end says what it holds`() throws {
        let frame = SamplePacket.with {
            $0.farAddress = .known(nil)
            $0.farPort = .known(nil)
            $0.layers = [.ethernet, .arp]
        }
        #expect(try answer("port:443", frame) == .no)
        #expect(try answer("not port:443", frame) == .yes)
        #expect(try answer("address:0.0.0.0/0", frame) == .no)
        #expect(try answer("has:port or has:address", frame) == .no)
        let broken = SamplePacket.with {
            $0.layers = [.ethernet, .ipv4]
            $0.isReadToTheEnd = false
        }
        #expect(try answer("protocol:ipv4", broken) == .yes)
        #expect(try answer("protocol:dns", broken) == .notKnown)
        let nothing = SamplePacket.with {
            $0.layers = []
            $0.isReadToTheEnd = false
            $0.length = .unknown(.notReported)
        }
        #expect(try answer("has:protocol", nothing) == .no)
        // Read to its end and holding none of these protocols: each is known, and none is there.
        #expect(try answer("has:protocol", SamplePacket.with { $0.layers = [] }) == .no)
        #expect(try answer("length:5", nothing) == .notKnown)
        #expect(try answer("has:length", nothing) == .no)
    }

    /// A filter made for one kind of record and asked about the other: a key the record does not have is not known.
    @Test func `a key of the other kind of record is not known`() throws {
        let connections = try parsed("verdict:held")
        #expect(FilterEvaluator(connections).answer(for: SamplePacket()) == .notKnown)
        let all = "tls:1.3 or tls:none or rule:x or sent:1 or received:1 or bytes:1 or duration:1s"
        #expect(try FilterEvaluator(parsed(all)).answer(for: SamplePacket()) == .notKnown)
        #expect(try FilterEvaluator(parsed("has:verdict")).answer(for: SamplePacket()) == .no)
        let packets = try parsed("length:1514", for: .packets)
        #expect(FilterEvaluator(packets).answer(for: SampleConnection.facts()) == .notKnown)
    }

    // MARK: The count

    @Test func `records are counted by the answer, and none is left out`() throws {
        let records = [
            SampleConnection.facts(),
            SampleConnection.with { $0.pid = .known(1) },
            SampleConnection.with { $0.pid = .unknown(.notReported) },
            SampleConnection.unknown,
        ]
        let count = try FilterEvaluator(parsed("pid:47102")).count(records)
        #expect(count == FilterCount(matching: 1, notMatching: 1, notKnown: 2))
        #expect(count.total == 4)
        #expect(try FilterEvaluator(parsed("")).count(records) == FilterCount(matching: 4))
        #expect(try FilterEvaluator(parsed("not pid:47102")).count(records).matching == 1)
        #expect(try FilterEvaluator(parsed("pid:1")).count([FilterConnection]()) == FilterCount())
        var added = FilterCount()
        for answer in FilterAnswer.allCases + [.yes] {
            added.add(answer)
        }
        #expect(added == FilterCount(matching: 2, notMatching: 1, notKnown: 1))
        #expect(added.total == 4)
    }

    /// What is prepared from a filter holds names a person copied, and what it reads holds observed ones.
    @Test func `nothing made for matching prints a name or an address`() throws {
        let evaluator = try FilterEvaluator(parsed("actor:\"Secret Name\" or host:secret.example"))
        for value in [evaluator, SampleConnection.facts()] as [Any] {
            var dumped = ""
            dump(value, to: &dumped)
            let printed = "\(value) \(String(reflecting: value)) \(dumped)".lowercased()
            for secret in ["secret", "claude", "node", "203", "example", "47102"] {
                #expect(!printed.contains(secret))
            }
        }
    }
}
