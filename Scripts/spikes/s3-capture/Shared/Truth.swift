// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// What the lab did, for the tally to check a capture against: its processes' numbers, and for each connection which
/// process had which end of it.
///
/// This is not a report. It holds process numbers, ports and the public site's address, so it stays on the Mac it was
/// made on, only its owner can read it, and the steps delete it after each run. No value of it is ever printed.
package struct Truth: Codable, Sendable, Equatable {
    package static let formatVersion = 1

    package var format = Truth.formatVersion
    package var processes: [TruthProcess] = []
    package var endpoints: [TruthEndpoint] = []

    package init() {}
}

/// The part of the lab's traffic a packet belongs to.
package enum TrafficGroup: String, ReportEnum {
    /// TCP and UDP inside the lab's own process, on the loopback interface.
    case loopbackTCP, loopbackUDP
    /// The public page, fetched over a socket and over Apple's Network framework.
    case pageSocket, pageNetwork
    /// The connections of children that live about 20 milliseconds, copies of the lab.
    case shortChild
    /// The connection of a child that is another program, `curl`.
    case otherNameChild
    /// The large transfer inside the lab's own process, on the loopback interface.
    case bulk
    /// Apple's `networkQuality`, started by the lab. Its connections are known by its process number only.
    case load
}

/// One process of the lab.
package struct TruthProcess: Codable, Sendable, Equatable {
    package var process: Int32
    /// The group its connections count in when the truth does not list them; nil for the lab itself, which lists all.
    package var group: TrafficGroup?

    package init(process: Int32, group: TrafficGroup?) {
        self.process = process
        self.group = group
    }
}

/// The transports the lab uses.
package enum Transport: String, Codable, Sendable, Hashable, CaseIterable {
    case tcp, udp
}

/// One end of a connection: the process that has it, its port, and the other end's address and port.
package struct TruthEndpoint: Codable, Sendable, Equatable {
    package var group: TrafficGroup
    package var process: Int32
    package var transport: Transport
    package var localPort: UInt16
    package var remotePort: UInt16
    /// The other end's address: 4 bytes or 16.
    package var remoteAddress: [UInt8]

    package init(
        group: TrafficGroup,
        process: Int32,
        transport: Transport,
        localPort: UInt16,
        remotePort: UInt16,
        remoteAddress: [UInt8]
    ) {
        self.group = group
        self.process = process
        self.transport = transport
        self.localPort = localPort
        self.remotePort = remotePort
        self.remoteAddress = remoteAddress
    }
}

/// Writes and reads the truth file.
package enum TruthFile {
    /// The largest file read, and the most entries of each kind.
    package static let byteLimit = 1_048_576
    package static let entryLimit = 4096

    package enum Failure: Error, Equatable {
        case exists, notWritten, missing, refused
    }

    /// Writes the truth whole: to a new file beside `path`, then renamed to it, so that a reader that finds `path`
    /// finds all of it. Neither step replaces a file that is there.
    package static func write(_ truth: Truth, to path: String) throws(Failure) {
        guard let json = try? JSONEncoder().encode(truth) else {
            throw .notWritten
        }
        let part = path + ".part"
        try NewFile.write(Array(json), to: part)
        guard renamex_np(part, path, UInt32(RENAME_EXCL)) == 0 else {
            let taken = errno == EEXIST
            unlink(part)
            throw taken ? .exists : .notWritten
        }
    }

    /// Whether anything is at `path`, a dangling link included.
    package static func exists(at path: String) -> Bool {
        var facts = stat()
        return lstat(path, &facts) == 0
    }

    /// Reads a truth file: a regular file of this user's, no larger than the limit, of this format, every value in
    /// range.
    package static func read(_ path: String) throws(Failure) -> Truth {
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else {
            throw errno == ENOENT ? .missing : .refused
        }
        defer { close(descriptor) }
        var facts = stat()
        guard fstat(descriptor, &facts) == 0, facts.st_mode & S_IFMT == S_IFREG, facts.st_uid == geteuid(),
              facts.st_size > 0, facts.st_size <= byteLimit
        else {
            throw .refused
        }
        var bytes = [UInt8](repeating: 0, count: Int(facts.st_size))
        var filled = 0
        while filled < bytes.count {
            let count = bytes.withUnsafeMutableBytes { buffer in
                Darwin.read(descriptor, buffer.baseAddress?.advanced(by: filled), buffer.count - filled)
            }
            guard count > 0 else {
                throw .refused
            }
            filled += count
        }
        guard let truth = try? JSONDecoder().decode(Truth.self, from: Data(bytes)), isSound(truth) else {
            throw .refused
        }
        return truth
    }

    private static func isSound(_ truth: Truth) -> Bool {
        truth.format == Truth.formatVersion
            && truth.processes.count <= entryLimit && truth.endpoints.count <= entryLimit
            && truth.processes.allSatisfy { $0.process > 0 }
            && truth.endpoints.allSatisfy { end in
                end.process > 0 && end.localPort > 0 && end.remotePort > 0
                    && (end.remoteAddress.count == 4 || end.remoteAddress.count == 16)
            }
    }
}

/// Makes a file that was not there, readable by its owner only, and writes it whole.
package enum NewFile {
    package static func write(_ bytes: [UInt8], to path: String) throws(TruthFile.Failure) {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            throw errno == EEXIST ? .exists : .notWritten
        }
        var written = 0
        while written < bytes.count {
            let count = bytes.withUnsafeBytes { buffer in
                Darwin.write(descriptor, buffer.baseAddress?.advanced(by: written), buffer.count - written)
            }
            if count < 0, errno == EINTR {
                continue
            }
            guard count > 0 else {
                close(descriptor)
                unlink(path)
                throw .notWritten
            }
            written += count
        }
        guard close(descriptor) == 0 else {
            throw .notWritten
        }
    }
}
