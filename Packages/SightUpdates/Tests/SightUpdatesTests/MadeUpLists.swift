// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation

/// Lists of versions, signed with a key that is made for one test and never leaves its memory.
struct MadeUpLists: Sendable {
    private let key = Curve25519.Signing.PrivateKey()

    /// The key's public half, as an app's Info.plist holds it.
    var publicKey: String {
        key.publicKey.rawRepresentation.base64EncodedString()
    }

    /// A list with one release that is newer than the made-up app, one that is the same, and one that is older by its
    /// build number and newer by its version.
    var newer: Data {
        signed(Self.list(version: "1.0.1", build: "4"))
    }

    var same: Data {
        signed(Self.list(version: "1.0.0", build: "3"))
    }

    var older: Data {
        signed(Self.list(version: "9.0.0", build: "2"))
    }

    /// A text with the library's signature block under it, as its own tool writes it.
    func signed(_ text: Data) -> Data {
        // A key that was made in memory can always sign.
        let signature = try! key.signature(for: text).base64EncodedString() // swiftlint:disable:this force_try
        return text
            + Data("<!-- sparkle-signatures:\nedSignature: \(signature)\nlength: \(text.count)\n-->\n".utf8)
    }

    /// A list with a newer release that says what it needs, as elements of the list.
    func newer(needing needs: String) -> Data {
        signed(Self.list(version: "1.0.1", build: "4", needs: needs))
    }

    /// A list that names one release and is not signed. The file it names is on the server the list comes from, and is
    /// never there whole.
    static func list(version: String, build: String, needs: String = "") -> Data {
        Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
        <channel><title>Made up</title><item><title>\(version)</title>
        <sparkle:version>\(build)</sparkle:version>
        <sparkle:shortVersionString>\(version)</sparkle:shortVersionString>\(needs)
        <description sparkle:format="plain-text"><![CDATA[Names two more agents.
        <b>No markup</b> is read.]]></description>
        <enclosure url="new.dmg" length="1000" type="application/octet-stream"
        sparkle:edSignature="\(Data(count: 64).base64EncodedString())"/></item></channel></rss>

        """.utf8)
    }
}
