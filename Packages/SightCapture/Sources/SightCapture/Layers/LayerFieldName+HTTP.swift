// SPDX-License-Identifier: Apache-2.0

public extension LayerFieldName {
    /// The fields of an HTTP/1.1 message's first line and headers. What may be a credential is always hidden
    /// (`LayerFieldValue.hidden`): its field says where it is and how long, and nothing else does.
    enum HTTP: String, Sendable, Hashable, CaseIterable {
        /// What a request asks to be done, such as `GET`.
        case method
        /// What a request is about: a path, a whole address, or a host and a port. Up to what is hidden in it.
        case target
        /// The version of HTTP the message is written in.
        case version
        /// How a request went, as three digits.
        case statusCode
        /// Words that go with the status code. Up to what is hidden in them.
        case reason
        /// One header, with every line it takes: a group.
        case header
        /// A header's name.
        case headerName
        /// A header's value, or the part of it on one line, up to what is hidden in it. Hidden itself when the header's
        /// name, or the scheme the value starts with, says that the value may be a credential.
        case headerValue
        /// The rest of a target, a reason or a value from its first `?` or `#` on. In an address that is a query or a
        /// fragment, which may carry a credential. Always hidden.
        case query
        /// The rest of a target, a reason or a value from an address's user name on, which a password may follow. Also
        /// from where a user name may stand when the rest of the value is not here. Always hidden.
        case userInformation
        /// The rest of a target, a reason or a value from the value of a parameter on whose name says that it may be a
        /// credential, such as a session's in an address. Always hidden.
        case parameterValue
        /// The characters between two parts of a line: a space, or a header's colon and the space after it.
        case separator
        /// The characters that end a line, with any space before them.
        case lineEnd
        /// The empty line that ends the headers.
        case headersEnd
        /// Headers past the most that are read (`LayerLimits`). Always hidden.
        case headersNotRead
    }
}
