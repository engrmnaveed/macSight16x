// SPDX-License-Identifier: Apache-2.0

/// One end of a connection: an address and a port.
public struct Endpoint: Sendable, Codable, Hashable {
    /// The address.
    public var address: InternetAddress

    /// The port number.
    public var port: UInt16

    /// Makes an endpoint from an address and a port.
    public init(address: InternetAddress, port: UInt16) {
        self.address = address
        self.port = port
    }
}
