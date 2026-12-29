// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What a client of the lab's server asks for: the number of the connection in the lab's books, and how long the server
/// is to hold it before it answers. It is the path of a plain web request, so that `curl` can send it.
struct LabRequest: Sendable, Hashable {
    /// The longest hold, in milliseconds.
    static let longestHold = 60000

    /// The highest number.
    static let highestNumber = 999_999_999

    /// The longest request that is read.
    static let byteLimit = 1024

    /// What tells this run's requests from any other's: the server answers no other.
    let token: UInt32

    let number: Int

    /// In milliseconds.
    let hold: Int

    /// Makes a request, or `nil` for a number or a hold outside the limits.
    init?(token: UInt32, number: Int, hold: Int) {
        guard 0 ... Self.highestNumber ~= number, 0 ... Self.longestHold ~= hold else { return nil }
        self.token = token
        self.number = number
        self.hold = hold
    }

    /// The path that asks for it. It holds digits and slashes alone, so it can stand in a shell's script as it is.
    var path: String {
        "/\(token)/\(number)/\(hold)"
    }

    /// What a client that is not `curl` sends.
    var bytes: [UInt8] {
        Array("GET \(path) HTTP/1.0\r\n\r\n".utf8)
    }

    /// What the server answers, once the hold is over.
    static let answer = Array("HTTP/1.0 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)

    /// What the bytes received until now come to.
    enum Reading: Equatable {
        case incomplete
        case refused
        case request(LabRequest)
    }

    /// Reads a request of a run. Any process of this Mac can connect to the port, so what comes is not trusted: a
    /// request that is too long, or is not this run's to the letter, is refused.
    static func read(_ bytes: [UInt8], token: UInt32) -> Reading {
        guard let end = bytes.firstIndex(of: UInt8(ascii: "\n")) else {
            return bytes.count < byteLimit ? .incomplete : .refused
        }
        guard end < byteLimit else { return .refused }
        // The whole head has to be here, or what the client still sends would reach a closed socket.
        guard bytes.suffix(4).elementsEqual("\r\n\r\n".utf8) else {
            return bytes.count < byteLimit ? .incomplete : .refused
        }
        guard let words = String(bytes: bytes[..<end], encoding: .ascii)?.split(separator: " "), words.count == 3,
              words[0] == "GET"
        else { return .refused }
        let parts = words[1].split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0].isEmpty, parts[1] == String(token), let number = Int(parts[2]),
              let hold = Int(parts[3]), let request = LabRequest(token: token, number: number, hold: hold),
              request.path == words[1]
        else { return .refused }
        return .request(request)
    }
}
