// SPDX-License-Identifier: Apache-2.0

import Darwin

/// The fixed names and numbers both tools know.
package enum Fixed {
    /// The lab tool's program name, as the system gives it in a packet's label.
    package static let labName = "s3-lab"
    /// The one public site the lab talks to. IANA keeps it for use in documentation (RFC 2606), with a small web page.
    package static let publicHost = "example.com"
    /// The byte the lab's own transfers and datagrams, and what its short children send, are made of. The page
    /// requests, the answer to a child, and what other programs send are not.
    package static let patternByte: UInt8 = 0x53
}

/// How many seconds a tool may run before the system ends it, whatever it is doing.
///
/// Every loop here has a deadline of its own. This is the second bound, for a call that does not come back, such as a
/// name lookup: the system's alarm signal ends the process.
package enum Watchdog {
    package static func start(seconds: UInt32) {
        alarm(seconds)
    }
}

/// Both tools read or make network traffic, and need no privilege for it. Neither runs as root.
package enum Privilege {
    package static var isRoot: Bool {
        geteuid() == 0 || getuid() == 0
    }
}
