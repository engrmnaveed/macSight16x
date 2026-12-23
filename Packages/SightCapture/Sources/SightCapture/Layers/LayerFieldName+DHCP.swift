// SPDX-License-Identifier: Apache-2.0

public extension LayerFieldName {
    /// The fields of a DHCP message. The values of the options a person is likely to look for have names of their own;
    /// any other option's value is an address, a number, text or bytes, and its code says what for.
    enum DHCP: String, Sendable, Hashable, CaseIterable {
        /// Which way the message goes: 1 from a client, 2 from a server.
        case operation
        /// The kind of hardware address: 1 for Ethernet.
        case hardwareType
        /// How long the hardware address is.
        case hardwareLength
        /// How many relay agents passed the message on.
        case hops
        /// A number the client chose, which ties the answers to its question.
        case transaction
        /// How long the client has been asking, in seconds.
        case seconds
        /// Whether the client asks for the answer to be sent to every device on its network.
        case isBroadcast
        /// Bits kept for later use.
        case reserved
        /// The address the client has, when it has one.
        case clientAddress
        /// The address the server gives the client.
        case yourAddress
        /// The server to use in the next step of starting up.
        case nextServer
        /// The relay agent the message came through.
        case relayAgent
        /// The client's hardware address.
        case clientHardware
        /// The bytes of the hardware address's field that it does not use.
        case hardwarePadding
        /// The server's name. All of its field, hidden, when the capture ends before the message says whether the field
        /// has options instead, which may hold a password.
        case serverName
        /// The name of the file to start up from. All of its field, hidden, when the capture ends before the message
        /// says whether the field has options instead, which may hold a password.
        case bootFile
        /// The rest of a name or of an option's text from where it may hold a credential on: the user name or the query
        /// of an address, or the value of a parameter whose name says so. Always hidden.
        case hiddenText
        /// Bytes after a text that its field or its option does not need.
        case textPadding
        /// The four bytes that say options follow.
        case cookie
        /// What a BOOTP message without those four bytes has in the place of options.
        case vendorArea
        /// Options that take the place of the server's name: a group.
        case serverNameOptions
        /// Options that take the place of the file's name: a group.
        case bootFileOptions
        /// The message's options: a group.
        case options
        /// One option: a group.
        case option
        /// Which option it is.
        case optionCode
        /// The length of an option's value.
        case optionLength
        /// Bytes that fill the space between options or after the last.
        case optionPadding
        /// Options, or addresses and numbers in one, past the most that are read (`LayerLimits`). Options are hidden.
        case optionsNotRead
        /// The value of an option with no layout here, or of one that is sent in several parts.
        case optionData
        /// An address in an option with no name of its own here.
        case optionAddress
        /// A number in an option with no name of its own here.
        case optionNumber
        /// The text of an option with no name of its own here.
        case optionText
        /// The authentication of the message (RFC 3118), which may be a password. Always hidden.
        case authentication
        /// The mask of the client's network.
        case subnetMask
        /// How far the client's clock is from Coordinated Universal Time, in seconds: a signed number of 32 bits, given
        /// here as it is written.
        case timeOffset
        /// A router the client can use.
        case router
        /// A server that answers DNS questions.
        case nameServer
        /// The client's name.
        case hostName
        /// The domain the client should look names up in.
        case domainName
        /// The largest packet the client should send.
        case interfaceMTU
        /// The address that reaches every device on the client's network.
        case broadcastAddress
        /// A server that gives the time (NTP).
        case timeServer
        /// Information whose layout the vendor defines.
        case vendorInformation
        /// The address the client asks for.
        case requestedAddress
        /// How long the address may be used, in seconds.
        case leaseTime
        /// Which of the two name fields hold options: 1 the file's, 2 the server's, 3 both.
        case overload
        /// What the message does: 1 discover, 2 offer, 3 request, 4 decline, 5 acknowledge, 6 refuse, 7 release,
        /// 8 inform.
        case messageType
        /// The server the message is from or for.
        case serverIdentifier
        /// The code of an option the client asks for.
        case requestedOption
        /// Words from the server or the client about what went wrong.
        case message
        /// The longest message the client takes.
        case maximumMessageSize
        /// When the client should ask to keep its address, in seconds.
        case renewalTime
        /// When the client should ask any server to keep its address, in seconds.
        case rebindingTime
        /// What kind of client it is, as its vendor names it.
        case vendorClass
        /// What kind of identifier the client has: a kind of hardware address, or 0.
        case clientIdentifierType
        /// What the client is known by.
        case clientIdentifier
        /// The name of the server to start up from.
        case bootServerName
        /// The name of the file to start up from, given in an option.
        case bootFileName
    }
}
