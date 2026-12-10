// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Builds TLS ClientHellos from their parts (RFC 8446 §4.1.2), so that each test changes one thing in a valid
/// hello. Names are the ones reserved for examples; key shares and other opaque fields are filler.
struct ClientHelloBuilder {
    /// One extension (RFC 8446 §4.2).
    enum Extension: Sendable {
        /// server_name (RFC 6066 §3): the entries of its list, each a name type and its bytes.
        case serverNameList([(type: UInt8, name: [UInt8])], listLength: Int? = nil)
        /// application_layer_protocol_negotiation (RFC 7301 §3.1).
        case protocolList([[UInt8]], listLength: Int? = nil)
        /// supported_versions (RFC 8446 §4.2.1).
        case versions([UInt16], listLength: Int? = nil)
        /// encrypted_client_hello (RFC 9849 §5): its type, then for an outer one its fields.
        case echOuter(enc: [UInt8], payload: [UInt8])
        case echType(UInt8, rest: [UInt8])
        /// Any other extension, as its type and data.
        case other(UInt16, [UInt8])

        static func serverName(_ name: String) -> Extension {
            .serverNameList([(0, Array(name.utf8))])
        }

        static func protocols(_ names: [String]) -> Extension {
            .protocolList(names.map { Array($0.utf8) })
        }

        static let typicalECH = Extension.echOuter(
            enc: [UInt8](repeating: 0x3C, count: 32),
            payload: [UInt8](repeating: 0x7E, count: 144)
        )
    }

    static let serverNameType: UInt16 = 0
    static let protocolsType: UInt16 = 16
    static let versionsType: UInt16 = 43
    static let echType: UInt16 = 0xFE0D

    var legacyVersion: UInt16 = 0x0303
    var random: [UInt8] = (0 ..< 32).map { UInt8($0) }
    var sessionID: [UInt8] = .init(repeating: 0x5A, count: 32)
    var cipherSuites: [UInt16] = [0x1301, 0x1302, 0x1303]
    var compressionMethods: [UInt8] = [0]
    /// The extensions, or `nil` for a hello with no extensions block at all.
    var extensions: [Extension]? = [
        .serverName("www.example.com"),
        .protocols(["h2", "http/1.1"]),
        .versions([0x0304, 0x0303]),
    ]
    /// A length to write for the extensions block in place of its real length.
    var extensionsLength: Int?
    /// Bytes added at the end of the body, after the extensions block.
    var trailing: [UInt8] = []
    /// A length to write for the handshake message in place of its real length.
    var handshakeLength: Int?

    init(extensions: [Extension]? = nil) {
        if let extensions {
            self.extensions = extensions
        }
    }

    /// A hello shaped like a current browser's: GREASE values, a large post-quantum key share and an Encrypted
    /// Client Hello extension. Every opaque byte is filler.
    static func browserLike(serverName: String = "www.example.com") -> ClientHelloBuilder {
        var hello = ClientHelloBuilder(extensions: [
            .other(0x0A0A, []),
            .serverName(serverName),
            .other(23, []),
            .other(65281, [0]),
            .other(10, [0, 8, 0x1A, 0x1A, 0x11, 0xEC, 0, 0x1D, 0, 0x17]),
            .other(11, [1, 0]),
            .other(35, []),
            .protocols(["h2", "http/1.1"]),
            .other(5, [1, 0, 0, 0, 0]),
            .other(13, [0, 8, 4, 3, 8, 4, 4, 1, 5, 3]),
            .other(18, []),
            .other(51, keyShare()),
            .other(45, [1, 1]),
            .versions([0x2A2A, 0x0304, 0x0303]),
            .other(27, [2, 0, 2]),
            typicalECH,
            .other(0x1A1A, [0]),
        ])
        hello.cipherSuites = [0x3A3A, 0x1301, 0x1302, 0x1303, 0xC02B, 0xC02F, 0xC02C, 0xC030, 0xCCA9, 0xCCA8]
        return hello
    }

    static let typicalECH = Extension.typicalECH

    /// A key_share extension's data: an X25519MLKEM768 share of 1,216 filler bytes and an X25519 share of 32.
    static func keyShare() -> [UInt8] {
        var writer = ByteWriter()
        writer.prefixed("key shares", width: 2) { shares in
            shares.uint16(0x11EC)
            shares.prefixed("share", width: 2) { $0.append([UInt8](repeating: 0x42, count: 1216)) }
            shares.uint16(0x001D)
            shares.prefixed("share", width: 2) { $0.append([UInt8](repeating: 0x24, count: 32)) }
        }
        return writer.bytes
    }

    /// The ClientHello's body, from legacy_version to the end of its extensions.
    func body() -> ByteWriter {
        var writer = ByteWriter()
        writer.uint16(legacyVersion)
        writer.append(random)
        writer.prefixed("session id length", width: 1) { $0.append(sessionID) }
        writer.prefixed("cipher suites length", width: 2) { suites in
            for suite in cipherSuites {
                suites.uint16(suite)
            }
        }
        writer.prefixed("compression methods length", width: 1) { $0.append(compressionMethods) }
        if let extensions {
            writer.prefixed("extensions length", width: 2, stated: extensionsLength) { block in
                for item in extensions {
                    Self.write(item, into: &block)
                }
            }
        }
        writer.append(trailing)
        return writer
    }

    /// The handshake message: its type, its three-byte length and its body (RFC 8446 §4).
    func handshake() -> ByteWriter {
        let body = body()
        var writer = ByteWriter()
        writer.byte(1)
        writer.length("handshake length", width: 3, value: handshakeLength ?? body.count)
        writer.append(body)
        return writer
    }

    /// The handshake message in records (RFC 8446 §5.1): one record, or one for each of `fragments`' sizes and
    /// one more for what is left.
    func records(fragments: [Int] = [], version: UInt16 = 0x0301) -> ByteWriter {
        let message = handshake()
        var writer = ByteWriter()
        var start = 0
        for size in fragments + [message.count] where start < message.count {
            let end = min(message.count, start + size)
            writer.byte(22)
            writer.uint16(version)
            writer.length("record length", width: 2, value: end - start)
            if fragments.isEmpty {
                writer.append(message)
            } else {
                writer.append(Array(message.bytes[start ..< end]))
            }
            start = end
        }
        return writer
    }

    var bytes: [UInt8] {
        records().bytes
    }

    private static func write(_ item: Extension, into block: inout ByteWriter) {
        switch item {
        case let .serverNameList(entries, listLength):
            block.uint16(serverNameType)
            block.prefixed("server name extension length", width: 2) { data in
                data.prefixed("server name list length", width: 2, stated: listLength) { list in
                    for entry in entries {
                        list.byte(entry.type)
                        list.prefixed("host name length", width: 2) { $0.append(entry.name) }
                    }
                }
            }
        case let .protocolList(names, listLength):
            block.uint16(protocolsType)
            block.prefixed("ALPN extension length", width: 2) { data in
                data.prefixed("ALPN list length", width: 2, stated: listLength) { list in
                    for name in names {
                        list.prefixed("protocol name length", width: 1) { $0.append(name) }
                    }
                }
            }
        case let .versions(versions, listLength):
            block.uint16(versionsType)
            block.prefixed("supported versions extension length", width: 2) { data in
                data.prefixed("versions length", width: 1, stated: listLength) { list in
                    for version in versions {
                        list.uint16(version)
                    }
                }
            }
        case let .echOuter(enc, payload):
            block.uint16(echType)
            block.prefixed("ECH extension length", width: 2) { data in
                data.byte(0)
                data.uint16(0x0001)
                data.uint16(0x0001)
                data.byte(0x2F)
                data.prefixed("ECH enc length", width: 2) { $0.append(enc) }
                data.prefixed("ECH payload length", width: 2) { $0.append(payload) }
            }
        case let .echType(type, rest):
            block.uint16(echType)
            block.prefixed("ECH extension length", width: 2) { data in
                data.byte(type)
                data.append(rest)
            }
        case let .other(type, data):
            block.uint16(type)
            block.prefixed("extension length", width: 2) { $0.append(data) }
        }
    }
}

/// Reads bytes with the parser under test.
func readHello(_ bytes: [UInt8]) -> TLSClientHelloReading {
    TLSClientHelloParser.parse(bytes.span)
}

/// Reads the first `prefix` of `bytes` with the parser under test, without copying them.
func readHello(_ bytes: [UInt8], prefix: Int) -> TLSClientHelloReading {
    TLSClientHelloParser.parse(bytes.span.extracting(0 ..< prefix))
}

/// The length of the shortest prefix of `bytes` whose reading is definite, or nil if the whole is not. Readings are
/// definite from that prefix on (the boundary tests check this), so it is found by halving.
func firstDefinitePrefix(_ bytes: [UInt8]) -> Int? {
    guard readHello(bytes).isDefinite else { return nil }
    var low = 0
    var high = bytes.count
    while low < high {
        let middle = (low + high) / 2
        if readHello(bytes, prefix: middle).isDefinite {
            high = middle
        } else {
            low = middle + 1
        }
    }
    return low
}

extension TLSClientHelloReading {
    /// The summary, if the reading is one.
    var summary: TLSClientHelloSummary? {
        if case let .clientHello(summary) = self {
            return summary
        }
        return nil
    }

    /// How many more bytes the reading asks for, if it asks for more.
    var moreBytesNeeded: Int? {
        if case let .needMoreBytes(count) = self {
            return count
        }
        return nil
    }

    /// Whether the reading asks for more bytes, whatever the count.
    var needsMoreBytes: Bool {
        moreBytesNeeded != nil
    }

    /// Whether the answer was read from a whole handshake message: a summary, or a fault in the hello's body. Every
    /// other answer comes from the records or the handshake header, and may come before the message is whole.
    var comesFromWholeMessage: Bool {
        switch self {
        case .clientHello:
            true
        case let .malformed(reason):
            switch reason {
            case .recordTooLong, .emptyRecord, .recordNotHandshake, .recordVersion, .helloTooShort,
                 .notAlignedWithRecord:
                false
            case .sessionID, .cipherSuites, .compressionMethods, .extensionsBlock, .extensionData, .repeatedExtension,
                 .serverName, .applicationProtocols, .supportedVersions, .encryptedClientHello:
                true
            }
        case .notTLS, .needMoreBytes, .tooLarge:
            false
        }
    }
}

extension TLSClientHelloSummary {
    /// The server name's text.
    var nameText: String? {
        serverName?.untrusted
    }

    var protocolTexts: [String] {
        applicationProtocols.map(\.untrusted)
    }
}
