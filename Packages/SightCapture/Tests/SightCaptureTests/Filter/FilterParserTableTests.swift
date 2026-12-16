// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Every key with every relation it takes, values at their edges, the units, quoting, wildcards, the keywords and their
/// precedence: what each text parses to, and the one text Sight writes it back as.
struct FilterParserTableTests {
    /// Text that parses, for connections, and the text it prints as.
    static let connections: [(String, String)] = [
        // Text keys: bare folds ASCII capitals when matched, quoted is exact; both keep the capitals as written.
        ("actor:claude-code", "actor:claude-code"),
        ("actor:\"Claude Code\"", "actor:\"Claude Code\""),
        ("ACTOR:Claude", "actor:Claude"),
        ("Actor:Cl*de", "actor:Cl*de"),
        ("actor:*code", "actor:*code"),
        ("actor:a**b", "actor:a**b"),
        ("actor:and", "actor:and"),
        ("actor:a:b", "actor:a:b"),
        ("process:node", "process:node"),
        ("process:\"node 47102\"", "process:\"node 47102\""),
        ("session:acme-api", "session:acme-api"),
        ("rule:\"Known app\"", "rule:\"Known app\""),
        ("rule:Anthropic", "rule:Anthropic"),
        ("actor:\"\\u{41}\\\"\\\\\"", "actor:\"A\\\"\\\\\""),
        ("actor:\"a\\u{200b}b\"", "actor:\"a\\u{200B}b\""),
        ("actor:\"\\u{000041}\"", "actor:\"A\""),
        ("actor:\"*\"", "actor:\"*\""),
        ("actor:\"(a or b)\"", "actor:\"(a or b)\""),
        // A combining mark after a character of its own value is written raw; with none before it, as an escape.
        ("actor:\"e\u{301}\"", "actor:\"e\u{301}\""),
        ("actor:e\u{301}", "actor:e\u{301}"),
        ("e\u{301}", "e\u{301}"),
        ("actor:\"a \u{301}\"", "actor:\"a \u{301}\""),
        ("actor:\"\\u{301}a\"", "actor:\"\\u{301}a\""),
        ("actor:\"\\u{200B}\\u{301}\"", "actor:\"\\u{200B}\\u{301}\""),
        ("actor:\"\\u{FFFC}\\u{1D159}\\u{16FE4}\"", "actor:\"\\u{FFFC}\\u{1D159}\\u{16FE4}\""),
        // Numbers.
        ("pid:1", "pid:1"),
        ("pid:2147483647", "pid:2147483647"),
        ("pid:047102", "pid:47102"),
        ("port:0", "port:0"),
        ("port:65535", "port:65535"),
        ("port:443", "port:443"),
        ("port:>1023", "port:>1023"),
        ("port:>=1024", "port:>=1024"),
        ("port:<1024", "port:<1024"),
        ("port:<=80", "port:<=80"),
        // Hosts: a bare name by the host rule, *. for a name and everything under it, quoted text as written.
        ("host:github.com", "host:github.com"),
        ("host:GitHub.com.", "host:github.com"),
        ("host:*.github.com", "host:*.github.com"),
        ("host:*.GitHub.COM", "host:*.github.com"),
        ("host:localhost", "host:localhost"),
        ("host:_dmarc.example.com", "host:_dmarc.example.com"),
        ("host:\"GitHub.com\"", "host:\"GitHub.com\""),
        ("host:\"not a host\"", "host:\"not a host\""),
        ("host:\"*.github.com\"", "host:\"*.github.com\""),
        // Addresses.
        ("address:203.0.113.7", "address:203.0.113.7"),
        ("address:203.0.113.0/24", "address:203.0.113.0/24"),
        ("address:203.0.113.7/32", "address:203.0.113.7"),
        ("address:0.0.0.0/0", "address:0.0.0.0/0"),
        ("address:2001:DB8::1", "address:2001:db8::1"),
        ("address:2001:db8:0:0:0:0:0:1/128", "address:2001:db8::1"),
        ("address:2001:db8::/32", "address:2001:db8::/32"),
        ("address:::1", "address:::1"),
        ("address:::/0", "address:::/0"),
        ("address:::ffff:203.0.113.7", "address:::ffff:203.0.113.7"),
        // Words, in any ASCII case when bare.
        ("dir:out", "dir:out"),
        ("dir:in", "dir:in"),
        ("DIR:OUT", "dir:out"),
        ("tls:1.0", "tls:1.0"),
        ("tls:1.1", "tls:1.1"),
        ("tls:1.2", "tls:1.2"),
        ("tls:1.3", "tls:1.3"),
        ("tls:none", "tls:none"),
        ("tls:NONE", "tls:none"),
        ("tls:>=1.2", "tls:>=1.2"),
        ("tls:<1.3", "tls:<1.3"),
        ("tls:>1.0", "tls:>1.0"),
        ("tls:<=1.1", "tls:<=1.1"),
        ("verdict:in-scope", "verdict:in-scope"),
        ("verdict:allowed", "verdict:allowed"),
        ("verdict:new", "verdict:new"),
        ("verdict:noted", "verdict:noted"),
        ("verdict:held", "verdict:held"),
        ("verdict:stopped", "verdict:stopped"),
        ("verdict:stopped-by-you", "verdict:stopped-by-you"),
        ("verdict:Seen-Only", "verdict:seen-only"),
        ("has:host", "has:host"),
        ("has:TLS", "has:tls"),
        ("has:verdict", "has:verdict"),
        // Sizes: decimal units, any case, written back in their shortest exact form, the larger unit on a tie.
        ("sent:0", "sent:0"),
        ("sent:999", "sent:999"),
        ("sent:1000", "sent:1KB"),
        ("sent:1kb", "sent:1KB"),
        ("sent:500b", "sent:500"),
        ("sent:>1MB", "sent:>1MB"),
        ("sent:1.2GB", "sent:1.2GB"),
        ("sent:1.5KB", "sent:1500"),
        ("sent:1.500KB", "sent:1500"),
        ("sent:0.001KB", "sent:1"),
        ("sent:100KB", "sent:100KB"),
        ("sent:0.5MB", "sent:500KB"),
        ("sent:1500MB", "sent:1.5GB"),
        ("sent:2TB", "sent:2TB"),
        ("sent:2000GB", "sent:2TB"),
        ("sent:18446744073709551615", "sent:18446744073709551615"),
        ("sent:18446744TB", "sent:18446744TB"),
        ("received:<=10MB", "received:<=10MB"),
        ("bytes:>=1.234KB", "bytes:>=1234"),
        ("bytes:<1.234MB", "bytes:<1234KB"),
        // Durations: a unit is needed; held as whole milliseconds.
        ("duration:1ms", "duration:1ms"),
        ("duration:0.001s", "duration:1ms"),
        ("duration:>5s", "duration:>5s"),
        ("duration:60s", "duration:60s"),
        ("duration:90min", "duration:1.5h"),
        ("duration:2min", "duration:2min"),
        ("duration:1H", "duration:1h"),
        ("duration:24h", "duration:1d"),
        ("duration:1.5S", "duration:1.5s"),
        ("duration:0s", "duration:0s"),
        ("duration:0ms", "duration:0s"),
        ("duration:<=1.25d", "duration:<=30h"),
        // Plain text.
        ("claude", "claude"),
        ("Claude", "Claude"),
        ("\"Claude Code\"", "\"Claude Code\""),
        ("\"and\"", "\"and\""),
        ("\"a:b\"", "\"a:b\""),
        ("sent", "sent"),
        ("-x", "-x"),
        // Joining: adjacency is and; not binds tightest, then and, then or; parentheses only where needed.
        ("a b", "a b"),
        ("a and b", "a b"),
        ("a AND b", "a b"),
        ("a or b", "a or b"),
        ("a OR b", "a or b"),
        ("a b or c", "a b or c"),
        ("a or b c", "a or b c"),
        ("a (b or c)", "a (b or c)"),
        ("(a or b)c", "(a or b) c"),
        ("not a", "not a"),
        ("NOT a b", "not a b"),
        ("not (a or b)", "not (a or b)"),
        ("not (a b)", "not (a b)"),
        ("not(a)", "not a"),
        ("not not a", "not not a"),
        ("(a)", "a"),
        ("((a b) c)", "a b c"),
        ("a or (b or c)", "a or b or c"),
        ("(a or b) or (c or d)", "a or b or c or d"),
        ("(a)(b)", "a b"),
        ("a\tand\nb\r", "a b"),
        ("", ""),
        ("   ", ""),
        // Beside a right-to-left letter, two parts of an and are joined by the word, so the text cannot be shown
        // reordered across the space between them.
        ("actor:\"\u{5D0}\" \"\u{5D1}\"", "actor:\"\u{5D0}\" and \"\u{5D1}\""),
        ("not \u{5D0} \u{5D1}", "not \u{5D0} and \u{5D1}"),
        ("\u{5D0} b", "\u{5D0} and b"),
        ("a \u{5D0}", "a and \u{5D0}"),
        ("port:443 \"\u{627}\"", "port:443 and \"\u{627}\""),
        ("(a or \u{5D0}) b", "(a or \u{5D0}) and b"),
        ("\"\u{5D0}!\" \"(1)\"", "\"\u{5D0}!\" and \"(1)\""),
        ("\u{5D0} and \u{5D1}", "\u{5D0} and \u{5D1}"),
        ("\u{5D0} or \u{5D1}", "\u{5D0} or \u{5D1}"),
        ("\"123\" \"456\"", "\"123\" \"456\""),
        // A modifier letter sets no direction, since some are neutral: the letter beyond it decides.
        ("\"\u{5D0}\u{2B9}\" \"\u{2B9}\u{5D1}\"", "\"\u{5D0}\u{2B9}\" and \"\u{2B9}\u{5D1}\""),
        ("\"\u{5D0}\u{2C6}\" b", "\"\u{5D0}\u{2C6}\" and b"),
        ("a\u{2B9} \u{2B9}b", "a\u{2B9} \u{2B9}b"),
        // The first letter of each right-to-left range, and the letters just outside two of them.
        ("\u{FB1D} b", "\u{FB1D} and b"),
        ("\u{FE70} b", "\u{FE70} and b"),
        ("\u{10800} b", "\u{10800} and b"),
        ("a \u{1E800}", "a and \u{1E800}"),
        ("\u{587} b", "\u{587} b"),
        ("\u{FB13} b", "\u{FB13} b"),
        // After a number, plain text that is a unit is joined by the word, so it does not read as the number's unit.
        ("sent:999 and b", "sent:999 and b"),
        ("not bytes:<5 and MB", "not bytes:<5 and MB"),
        ("port:443 and s", "port:443 and s"),
        ("sent:999 \"b\"", "sent:999 \"b\""),
        ("sent:999 bee", "sent:999 bee"),
        ("foo s", "foo s"),
        ("\"\u{E9}t\u{E9}\" \u{4E2D}", "\"\u{E9}t\u{E9}\" \u{4E2D}"),
        // The examples in the product documents, as the ruling writes them.
        (productExample, productExample),
        ("actor:\"Claude Code\" sent:>100KB", "actor:\"Claude Code\" sent:>100KB"),
        ("verdict:new", "verdict:new"),
        ("verdict:held or verdict:stopped", "verdict:held or verdict:stopped"),
    ]

    @Test(arguments: connections)
    func `each text parses for connections and prints in its one form`(_ input: String, _ printed: String) throws {
        let filter = try parsed(input)
        #expect(scalars(filter.text) == scalars(printed), "printed \(filter.text.debugDescription)")
        expectRoundTrip(filter)
    }

    @Test(arguments: packets)
    func `each text parses for packets and prints in its one form`(_ input: String, _ printed: String) throws {
        let filter = try parsed(input, for: .packets)
        #expect(scalars(filter.text) == scalars(printed), "printed \(filter.text.debugDescription)")
        expectRoundTrip(filter)
    }

    @Test func `a quoted value is exact and a bare value folds, and they are not the same filter`() throws {
        #expect(try onlyTerm("actor:\"Claude Code\"") == .actor(.exact(scalars("Claude Code"))))
        #expect(try onlyTerm("actor:Claude") == .actor(.folded(scalars("Claude"))))
        #expect(try onlyTerm("actor:\"Claude\"") != onlyTerm("actor:Claude"))
        #expect(try onlyTerm("actor:\"Claude\"") != onlyTerm("actor:\"claude\""))
        #expect(try onlyTerm("\"Claude\"") == .text(.exact(scalars("Claude"))))
        #expect(try onlyTerm("Claude") == .text(.folded(scalars("Claude"))))
        // Scalar by scalar: a precomposed letter and its decomposed form are different values.
        #expect(try onlyTerm("actor:\"\u{E9}\"") != onlyTerm("actor:\"e\u{301}\""))
        #expect(try onlyTerm("actor:\"\u{212A}\"") != onlyTerm("actor:\"K\""))
    }

    @Test func `a bare value with stars is a pattern of the text between them`() throws {
        #expect(try onlyTerm("actor:Cl*de") == .actor(.pattern([scalars("Cl"), scalars("de")])))
        #expect(try onlyTerm("process:*node*") == .process(.pattern([[], scalars("node"), []])))
        #expect(try onlyTerm("rule:a**b") == .rule(.pattern([scalars("a"), [], scalars("b")])))
        #expect(try onlyTerm("session:\"a*b\"") == .session(.exact(scalars("a*b"))))
    }

    @Test func `hosts are names, domains or quoted text`() throws {
        let github = try #require(HostName(ObservedString("github.com")))
        #expect(try onlyTerm("host:GitHub.com") == .host(.name(github)))
        #expect(try onlyTerm("host:*.github.com.") == .host(.domain(github)))
        #expect(try onlyTerm("host:\"GitHub.com\"") == .host(.quoted(scalars("GitHub.com"))))
    }

    @Test func `values read as what they say`() throws {
        #expect(try onlyTerm("port:>=1024") == .port(FilterComparison(.greaterOrEqual, 1024)))
        #expect(try onlyTerm("pid:47102") == .pid(47102))
        #expect(try onlyTerm("dir:out") == .direction(.outbound))
        #expect(try onlyTerm("dir:in") == .direction(.inbound))
        #expect(try onlyTerm("protocol:quic") == .protocol(.quic))
        #expect(try onlyTerm("tls:none") == .tls(.notUsed))
        #expect(try onlyTerm("tls:<1.3") == .tls(.version(FilterComparison(.less, .tls13))))
        #expect(try onlyTerm("tls:1.0") == .tls(.version(FilterComparison(.equal, .tls10))))
        #expect(try onlyTerm("verdict:stopped-by-you") == .verdict(.stoppedByYou))
        #expect(try onlyTerm("sent:>1.2MB") == .sent(FilterComparison(.greater, 1_200_000)))
        #expect(try onlyTerm("received:1TB") == .received(FilterComparison(.equal, 1_000_000_000_000)))
        #expect(try onlyTerm("bytes:<=5") == .bytes(FilterComparison(.lessOrEqual, 5)))
        #expect(try onlyTerm("length:1.5kb", for: .packets) == .length(FilterComparison(.equal, 1500)))
        #expect(try onlyTerm("duration:2min") == .duration(FilterComparison(.equal, 120_000)))
        #expect(try onlyTerm("duration:1d") == .duration(FilterComparison(.equal, 86_400_000)))
        #expect(try onlyTerm("has:process") == .has(.process))
        let prefix = try AddressPrefix(text: "203.0.113.0/24")
        #expect(try onlyTerm("address:203.0.113.0/24") == .address(prefix))
    }

    @Test func `not binds tighter than and, which binds tighter than or`() throws {
        let first = FilterNode.term(.text(.folded(scalars("a"))))
        let second = FilterNode.term(.text(.folded(scalars("b"))))
        let third = FilterNode.term(.text(.folded(scalars("c"))))
        #expect(try parsed("a b or c").root == .any([.all([first, second]), third]))
        #expect(try parsed("a or b c").root == .any([first, .all([second, third])]))
        #expect(try parsed("a and b or c").root == .any([.all([first, second]), third]))
        #expect(try parsed("not a b").root == .all([.not(first), second]))
        #expect(try parsed("not a or b").root == .any([.not(first), second]))
        #expect(try parsed("a (b or c)").root == .all([first, .any([second, third])]))
        #expect(try parsed("a (b c)").root == .all([first, second, third]))
        #expect(try parsed("(a or b) or c").root == .any([first, second, third]))
        #expect(try parsed("not not a").root == .not(.not(first)))
        #expect(try parsed("").root == nil)
    }

    @Test func `the same filter means the same subject and the same tree, in written order`() throws {
        #expect(try parsed("a and b") == parsed("a b"))
        #expect(try parsed("(a) (b)") == parsed("a b"))
        #expect(try parsed("a b") != parsed("b a"))
        #expect(try parsed("host:x") != parsed("host:x", for: .packets))
        #expect(try parsed("sent:1000") == parsed("sent:1KB"))
        #expect(try parsed("duration:60000ms") == parsed("duration:1min"))
    }
}
