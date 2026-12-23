// SPDX-License-Identifier: Apache-2.0

/// What a DHCP message's options say about how to read the message, looked up before any of it is read: whether the two
/// name fields, which come before the options, hold options too (RFC 2132 §9.3), and which options are sent in several
/// parts (RFC 3396 §5).
///
/// It looks at each option's code and length once. An option whose length runs past its field ends the look; the
/// reading then stops there too.
struct DHCPOutline {
    /// What a name field holds.
    enum NameField {
        /// A name.
        case name
        /// Options.
        case options
        /// Not known: the capture ends before the options have said.
        case unknown
    }

    static let serverNameSize = 64
    static let bootFileSize = 128
    /// The four bytes before the options: 99, 130, 83, 99 (RFC 2131 §3). A BOOTP message may have them too (RFC 2132
    /// §2), or others.
    static let cookie: [UInt8] = [99, 130, 83, 99]

    private(set) var serverName = NameField.unknown
    private(set) var bootFile = NameField.unknown
    /// Whether the options that say how to read the message are all here.
    private(set) var isWhole: Bool
    /// How many times each code is there, up to two.
    private var counts = [UInt8](repeating: 0, count: 256)

    /// Looks through a message from its server's name on. `isWhole` says whether all of its bytes are here.
    init(_ message: ArraySlice<UInt8>, isWhole: Bool) {
        self.isWhole = isWhole
        let names = message.prefix(Self.serverNameSize + Self.bootFileSize)
        let options = message.dropFirst(names.count)
        let cookie = options.prefix(Self.cookie.count)
        guard cookie.elementsEqual(Self.cookie) else {
            if isWhole || cookie.count == Self.cookie.count {
                serverName = .name
                bootFile = .name
            }
            return
        }
        var overload: UInt8 = 0
        let hasEnd = look(through: options.dropFirst(cookie.count)) { code, length, value in
            // Its length is 1 (RFC 2132 §9.3). One that says otherwise is not followed, though a byte may be there.
            if code == DHCPOptionLayout.overload, length == 1, let first = value.first {
                overload = first
            }
        }
        // Bytes after the End option say nothing.
        self.isWhole = isWhole || hasEnd
        guard self.isWhole else { return }
        if isInParts(DHCPOptionLayout.overload) {
            overload = 0
        }
        bootFile = overload == 1 || overload == 3 ? .options : .name
        serverName = overload == 2 || overload == 3 ? .options : .name
        if bootFile == .options {
            look(through: names.dropFirst(Self.serverNameSize)) { _, _, _ in }
        }
        if serverName == .options {
            look(through: names.prefix(Self.serverNameSize)) { _, _, _ in }
        }
    }

    /// Whether an option is there more than once, so that each is a part of one value, split at any byte.
    func isInParts(_ code: UInt8) -> Bool {
        counts[Int(code)] > 1
    }

    /// Counts the options of one field and hands each to `body`, up to the End option or to the end of the bytes here:
    /// its code, the length written for it, and as much of its value as is here. Returns whether it came to the End
    /// option.
    @discardableResult
    private mutating func look(
        through field: ArraySlice<UInt8>,
        _ body: (_ code: UInt8, _ length: Int, _ value: ArraySlice<UInt8>) -> Void
    ) -> Bool {
        var rest = field
        while let code = rest.popFirst() {
            if code == DHCPOptionLayout.pad {
                continue
            }
            if code == DHCPOptionLayout.end {
                return true
            }
            counts[Int(code)] = min(counts[Int(code)] + 1, 2)
            let length = Int(rest.popFirst() ?? 0)
            body(code, length, rest.prefix(length))
            rest = rest.dropFirst(length)
        }
        return false
    }
}
