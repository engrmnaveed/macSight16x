// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Walks a ClientHello's body field by field, as RFC 8446 §4.1.2 lays it out, and keeps only the summary.
///
/// Every vector's length is checked against its bounds and against what is left of its container before anything
/// in it is read. The random, the session id, the cipher suites, the compression methods and every extension but
/// four are skipped by their lengths and never copied.
enum TLSClientHelloBody {
    /// legacy_version (2), random (32), an empty legacy_session_id (1), one cipher suite with its length (2 + 2) and
    /// one compression method with its length (1 + 1).
    static let fixedBytes = 41

    static func summary(of body: Span<UInt8>) throws(TLSStop) -> TLSClientHelloSummary {
        var offset = 0
        let legacyVersion = try NameSourceWire.uint16(body, &offset, or: TLSStop.malformed(.helloTooShort))
        try NameSourceWire.skip(32, body, &offset, or: TLSStop.malformed(.helloTooShort))

        // opaque legacy_session_id<0..32>
        let session = try NameSourceWire.uint8(body, &offset, or: TLSStop.malformed(.sessionID))
        guard session <= 32 else { throw .malformed(.sessionID) }
        try NameSourceWire.skip(session, body, &offset, or: TLSStop.malformed(.sessionID))

        // CipherSuite cipher_suites<2..2^16-2>, two bytes each (RFC 8446 §3.4: a whole number of elements)
        let suites = try NameSourceWire.uint16(body, &offset, or: TLSStop.malformed(.cipherSuites))
        guard suites >= 2, suites % 2 == 0 else { throw .malformed(.cipherSuites) }
        try NameSourceWire.skip(suites, body, &offset, or: TLSStop.malformed(.cipherSuites))

        // opaque legacy_compression_methods<1..2^8-1>
        let methods = try NameSourceWire.uint8(body, &offset, or: TLSStop.malformed(.compressionMethods))
        guard methods >= 1 else { throw .malformed(.compressionMethods) }
        try NameSourceWire.skip(methods, body, &offset, or: TLSStop.malformed(.compressionMethods))

        var fields = TLSHelloExtensions()
        // No bytes after the compression methods: a hello with no extensions (RFC 8446 §4.1.2).
        if offset < body.count {
            // Extension extensions<8..2^16-1>, which ends the hello.
            let block = try NameSourceWire.uint16(body, &offset, or: TLSStop.malformed(.extensionsBlock))
            guard block >= 8, block == body.count - offset else { throw .malformed(.extensionsBlock) }
            try fields.read(body, from: offset)
        }
        return fields.summary(legacyVersion: legacyVersion)
    }
}

/// The four extensions Sight reads (RFC 8446 §4.2), and what it took from them.
struct TLSHelloExtensions {
    /// RFC 6066 §1.1.
    static let serverNameType = 0
    /// RFC 7301 §3.1.
    static let protocolsType = 16
    /// RFC 8446 §4.2.
    static let versionsType = 43
    /// RFC 9849 §5.
    static let encryptedHelloType = 0xFE0D
    /// NameType host_name (RFC 6066 §3).
    static let hostName = 0
    /// ECHClientHelloType outer (RFC 9849 §5).
    static let outerHello = 0

    private var seen: Set<Int> = []
    private var serverName: HostName?
    private var hasUnusableServerName = false
    private var protocols: [ObservedString] = []
    private var protocolsNotKept = 0
    private var supportedVersions: [TLSProtocolVersion]?
    private var hasEncryptedHello = false

    /// Reads every extension from `offset` to the end of `body`, which is the end of the block.
    mutating func read(_ body: Span<UInt8>, from start: Int) throws(TLSStop) {
        var offset = start
        while offset < body.count {
            let type = try NameSourceWire.uint16(body, &offset, or: TLSStop.malformed(.extensionsBlock))
            let length = try NameSourceWire.uint16(body, &offset, or: TLSStop.malformed(.extensionsBlock))
            let data = try NameSourceWire.range(length, body, &offset, or: TLSStop.malformed(.extensionData))
            try read(type: type, data: body.extracting(data))
        }
    }

    private mutating func read(type: Int, data: Span<UInt8>) throws(TLSStop) {
        switch type {
        case Self.serverNameType:
            try once(type)
            try readServerName(data)
        case Self.protocolsType:
            try once(type)
            try readProtocols(data)
        case Self.versionsType:
            try once(type)
            try readVersions(data)
        case Self.encryptedHelloType:
            try once(type)
            try readEncryptedHello(data)
        default:
            return
        }
    }

    /// There must not be two extensions of one type in a block (RFC 8446 §4.2). Only the four read here are
    /// checked: nothing else is taken from the block, so nothing else could be read two ways.
    private mutating func once(_ type: Int) throws(TLSStop) {
        guard seen.insert(type).inserted else { throw .malformed(.repeatedExtension) }
    }

    /// ServerNameList: server_name_list<1..2^16-1> of one ServerName, a host_name and opaque HostName<1..2^16-1>
    /// (RFC 6066 §3). A second entry is malformed rather than ignored, so no two readers can take different names.
    /// The name is kept only if it follows the observed host-name rule (`HostName`); otherwise it is counted.
    private mutating func readServerName(_ data: Span<UInt8>) throws(TLSStop) {
        let failure = TLSStop.malformed(.serverName)
        var offset = 0
        let list = try NameSourceWire.uint16(data, &offset, or: failure)
        guard list >= 1, list == data.count - offset,
              try NameSourceWire.uint8(data, &offset, or: failure) == Self.hostName else { throw failure }
        let length = try NameSourceWire.uint16(data, &offset, or: failure)
        guard length >= 1 else { throw failure }
        let name = try NameSourceWire.range(length, data, &offset, or: failure)
        guard offset == data.count else { throw failure }
        serverName = HostName(observedBytes: data.extracting(name))
        hasUnusableServerName = serverName == nil
    }

    /// ProtocolNameList: protocol_name_list<2..2^16-1> of opaque ProtocolName<1..2^8-1> (RFC 7301 §3.1). Names of
    /// printable ASCII without spaces are kept, up to `NameSourceLimits.tlsProtocolNamesKept`; the rest are counted.
    private mutating func readProtocols(_ data: Span<UInt8>) throws(TLSStop) {
        let failure = TLSStop.malformed(.applicationProtocols)
        var offset = 0
        let list = try NameSourceWire.uint16(data, &offset, or: failure)
        guard list >= 2, list == data.count - offset else { throw failure }
        while offset < data.count {
            let length = try NameSourceWire.uint8(data, &offset, or: failure)
            guard length >= 1 else { throw failure }
            let name = try NameSourceWire.range(length, data, &offset, or: failure)
            guard protocols.count < NameSourceLimits.tlsProtocolNamesKept, Self.isPrintable(data, name) else {
                protocolsNotKept += 1
                continue
            }
            var text: [UInt8] = []
            for index in name {
                text.append(data[index])
            }
            protocols.append(ObservedString(NameSourceWire.text(text)))
        }
    }

    /// Whether every byte in `range` is printable ASCII other than the space.
    private static func isPrintable(_ data: Span<UInt8>, _ range: Range<Int>) -> Bool {
        for index in range where !(0x21 ... 0x7E).contains(data[index]) {
            return false
        }
        return true
    }

    /// SupportedVersions in a ClientHello: ProtocolVersion versions<2..254> (RFC 8446 §4.2.1). Values outside the
    /// TLS 1.x family, GREASE values among them, name no version and are passed over.
    private mutating func readVersions(_ data: Span<UInt8>) throws(TLSStop) {
        let failure = TLSStop.malformed(.supportedVersions)
        var offset = 0
        let list = try NameSourceWire.uint8(data, &offset, or: failure)
        guard list >= 2, list <= 254, list % 2 == 0, list == data.count - offset else { throw failure }
        var versions: [TLSProtocolVersion] = []
        while offset < data.count {
            let value = try NameSourceWire.uint16(data, &offset, or: failure)
            if let version = TLSProtocolVersion(rawValue: UInt16(value)) {
                versions.append(version)
            }
        }
        supportedVersions = versions
    }

    /// ECHClientHello (RFC 9849 §5). A client-facing server expects an outer one from a client (§7); its cipher suite
    /// (4 bytes), config_id (1), enc<0..2^16-1> and payload<1..2^16-1> must fill it. None of it is kept. An inner one
    /// is what a client-facing server forwards to its backend server in split mode (§3.1, §3.2, §7.1, §7.2), so it
    /// can be met in the clear between the two. A hello with one is malformed here, and has no name.
    private mutating func readEncryptedHello(_ data: Span<UInt8>) throws(TLSStop) {
        let failure = TLSStop.malformed(.encryptedClientHello)
        var offset = 0
        guard try NameSourceWire.uint8(data, &offset, or: failure) == Self.outerHello else { throw failure }
        try NameSourceWire.skip(5, data, &offset, or: failure)
        let enc = try NameSourceWire.uint16(data, &offset, or: failure)
        try NameSourceWire.skip(enc, data, &offset, or: failure)
        let payload = try NameSourceWire.uint16(data, &offset, or: failure)
        guard payload >= 1 else { throw failure }
        try NameSourceWire.skip(payload, data, &offset, or: failure)
        guard offset == data.count else { throw failure }
        hasEncryptedHello = true
    }

    /// The summary. The highest version comes from supported_versions when the hello has it, since then the
    /// legacy version is not used for negotiation (RFC 8446 §4.2.1), and from the legacy version otherwise.
    func summary(legacyVersion: Int) -> TLSClientHelloSummary {
        let highest = supportedVersions.map { $0.max() } ?? TLSProtocolVersion(rawValue: UInt16(legacyVersion))
        return TLSClientHelloSummary(
            serverName: serverName.map { ObservedString($0.untrusted) },
            hasUnusableServerName: hasUnusableServerName,
            offersEncryptedClientHello: hasEncryptedHello,
            applicationProtocols: protocols,
            applicationProtocolsNotKept: protocolsNotKept,
            highestVersion: highest
        )
    }
}
