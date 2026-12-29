// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The kind of a signed data file: the text of the file's own `kind` field, which its signature also covers, so that
/// a file signed as one kind is never used as another (architecture §11).
public struct DataFileKind: Sendable, Hashable, CustomStringConvertible, PubliclyLoggable {
    /// The agent registry, `agents.json` (actors-and-agents §3).
    public static let agents = DataFileKind("agents")

    /// Sight's own list of browsers, `browsers.json` (actors-and-agents §3).
    public static let browsers = DataFileKind("browsers")

    /// Every kind there is: the one list a test holds to names of lower-case ASCII letters, no two alike. A kind added
    /// is added here, or that test cannot see it. Two kinds with one name would share one record of files used and
    /// one signed message, and a zero byte in a name would let a message be read two ways.
    static let all: [DataFileKind] = [agents, browsers]

    /// The kind's name: lower-case ASCII letters, the bytes a signature covers.
    let name: [UInt8]

    /// The kind's name, as its files' `kind` field writes it.
    public let description: String

    /// A kind named in the source, never from text read at run time. The name is lower-case ASCII letters only, so it
    /// holds no zero byte and a signed message has one reading. Only the kinds in `all` and tests make kinds.
    init(_ name: StaticString) {
        self.name = name.withUTF8Buffer { Array($0) }
        description = name.description
    }
}
