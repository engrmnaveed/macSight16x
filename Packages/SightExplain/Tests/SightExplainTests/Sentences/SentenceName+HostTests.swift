// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Host names in sentences: whole when short; when long, cut from the left at a dot and never inside the registrable
/// domain, so the part of the name its owner registered stays in view. The suffix list is the bundled one.
struct SentenceNameHostTests {
    static let label45 = String(repeating: "q", count: 45)
    static let label63 = String(repeating: "r", count: 63)

    @Test func `the bundled suffix list is read, so these cases test the cut and not a refusal`() {
        #expect(Suffixes.bundled.refusal == nil)
    }

    @Test func `a host of 40 characters or fewer is shown whole, look-alikes included`() throws {
        #expect(try Names.host("github.com.evil.example").shown == "github.com.evil.example")
        #expect(try Names.host("api.anthropic.com").shown == "api.anthropic.com")
        #expect(try Names.host("Files.Drop.Example.").shown == "files.drop.example")
        let forty = "a" + String(repeating: ".b", count: 19) + "c"
        #expect(forty.count == 40)
        #expect(try Names.host(forty).shown == forty)
    }

    @Test func `a long look-alike host still shows the domain it is registered under`() throws {
        let host = "github.com.login-and-account-recovery-for-github.evil.example"
        #expect(try Names.host(host).shown == "…evil.example")
    }

    @Test func `the cut keeps as many whole labels as fit in 40 characters with the ellipsis`() throws {
        let host = "aaaaaaaaaa.bbbbbbbbbb.cccccccccc.dddddddddd.shop.example.co.uk"
        let shown = try #require(try Names.host(host).shown)
        #expect(shown == "…dddddddddd.shop.example.co.uk")
        #expect(shown.count <= SentenceName.maximumCharacters)
    }

    @Test func `labels that fill exactly 40 characters with the ellipsis are kept`() throws {
        let kept = String(repeating: "k", count: 26) + ".evil.example"
        let shown = try #require(try Names.host("aaaaaaaaaa." + kept).shown)
        #expect(shown == "…" + kept)
        #expect(shown.count == SentenceName.maximumCharacters)
    }

    @Test func `a registrable domain longer than the cut is shown whole after the ellipsis`() throws {
        let domain = Self.label63 + ".example"
        #expect(try Names.host("www." + domain).shown == "…" + domain)
    }

    @Test func `a long host that is its own registrable domain is shown whole`() throws {
        let host = Self.label63 + ".example"
        #expect(try Names.host(host).shown == host)
    }

    @Test func `a name under a private-section suffix keeps the customer's label`() throws {
        // Under the ICANN section alone the registrable domain would be github.io, and the cut would drop the label
        // that names whose site it is.
        let host = "cdn-assets.\(Self.label45).github.io"
        #expect(try Names.host(host).shown == "…\(Self.label45).github.io")
    }

    @Test func `with no suffix list a long host is shown whole, never guessed at`() throws {
        let host = "aaaaaaaaaa.bbbbbbbbbb.cccccccccc.dddddddddd.shop.example.co.uk"
        #expect(try Names.host(host, suffixes: .notRead).shown == host)
    }

    @Test func `a long host with no registrable domain is shown whole`() throws {
        // One label: the default rule makes the whole host the public suffix.
        #expect(try Names.host(Self.label63).shown == Self.label63)
    }

    @Test func `an internationalized host shows as its ASCII labels, and Unicode is never a host name`() throws {
        #expect(try Names.host("xn--80ak6aa92e.com").shown == "xn--80ak6aa92e.com")
        // A Cyrillic letter in place of a Latin one: refused by the one host-name rule, so it never reaches a sentence.
        #expect(HostName(ObservedString("\u{430}pple.com")) == nil)
    }

    @Test func `a host is never marked as another name and never isolated`() throws {
        for text in ["macos.example", "sight", "example-agent.example", "stopped"] {
            let name = try Names.host(text)
            #expect(!name.readsAsAnother)
            #expect(name.shown == text)
        }
    }
}
