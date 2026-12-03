// SPDX-License-Identifier: Apache-2.0

import os

/// Writes to the unified log, under the product's subsystem and one part of the product's category.
///
/// The only way product code logs. `Scripts/check-logging.swift` rejects `os.Logger`, `os_log`, `NSLog` and `print`
/// anywhere else. Keep one per package and use it for every message there:
///
///     let log = SightLog(.net)
///     log.notice("Held a connection to \(host) after \(attempts, privacy: .public) attempts")
///
/// Every interpolated value is private: the log shows `<private>` in its place unless the Mac is set up to reveal
/// private data. `privacy: .public` shows a value in the clear and accepts only `PubliclyLoggable` types; see
/// `LogMessage`. Never log a secret value, private or not (security-privacy.md §5).
///
/// The levels are the unified log's own. A message is built only if its level is on, so a `debug` message costs
/// little while debug logging is off. Nothing is written to a file or sent anywhere.
///
/// **In the network filter**, do not log from `handleNewFlow` or anything it calls. Building a message allocates and
/// writing it hands it to the system, and that path does neither (CLAUDE.md hard rule 3). Count what happens in
/// memory, and log a summary from outside the hot path, for example when the filter starts or stops. Elsewhere the
/// filter logs like the rest of the product, in the `networkFilter` category.
public struct SightLog: Sendable {
    /// The subsystem every entry is filed under: the product's bundle identifier prefix.
    public static let subsystem = SightProduct.bundleIdentifierPrefix

    /// The most private values one entry keeps apart. Later ones are joined into the last, and stay private.
    static let privateValueLimit = 4

    /// The part of the product this log writes for.
    public let category: LogCategory

    private let osLog: OSLog
    private let logger: Logger

    /// Makes a log for one part of the product.
    public init(_ category: LogCategory) {
        self.category = category
        osLog = OSLog(subsystem: Self.subsystem, category: category.rawValue)
        logger = Logger(osLog)
    }

    /// Writes a message that helps only while debugging. Off unless the Mac is set up to keep debug messages.
    public func debug(_ message: @autoclosure () -> LogMessage) {
        write(message, as: .debug)
    }

    /// Writes a message that may help explain later what happened.
    public func info(_ message: @autoclosure () -> LogMessage) {
        write(message, as: .info)
    }

    /// Writes a message about something worth keeping a record of. The unified log's default level.
    public func notice(_ message: @autoclosure () -> LogMessage) {
        write(message, as: .default)
    }

    /// Writes a message about something that went wrong.
    public func error(_ message: @autoclosure () -> LogMessage) {
        write(message, as: .error)
    }

    /// Writes a message about a bug in Sight itself: something its own code assumed turned out false.
    public func fault(_ message: @autoclosure () -> LogMessage) {
        write(message, as: .fault)
    }

    /// Passes each private value to the unified log as its own private argument, so the log redacts exactly those.
    /// A log format has to be a literal, so there is one call for each number of private values.
    private func write(_ message: () -> LogMessage, as type: OSLogType) {
        guard osLog.isEnabled(type: type) else { return }
        let message = message().folded(toAtMost: Self.privateValueLimit)
        let head = message.head
        let parts = message.segments
        switch parts.count {
        case 0:
            logger.log(level: type, "\(head, privacy: .public)")
        case 1:
            logger.log(level: type, """
            \(head, privacy: .public)\
            \(parts[0].value, privacy: .private)\(parts[0].after, privacy: .public)
            """)
        case 2:
            logger.log(level: type, """
            \(head, privacy: .public)\
            \(parts[0].value, privacy: .private)\(parts[0].after, privacy: .public)\
            \(parts[1].value, privacy: .private)\(parts[1].after, privacy: .public)
            """)
        case 3:
            logger.log(level: type, """
            \(head, privacy: .public)\
            \(parts[0].value, privacy: .private)\(parts[0].after, privacy: .public)\
            \(parts[1].value, privacy: .private)\(parts[1].after, privacy: .public)\
            \(parts[2].value, privacy: .private)\(parts[2].after, privacy: .public)
            """)
        default:
            logger.log(level: type, """
            \(head, privacy: .public)\
            \(parts[0].value, privacy: .private)\(parts[0].after, privacy: .public)\
            \(parts[1].value, privacy: .private)\(parts[1].after, privacy: .public)\
            \(parts[2].value, privacy: .private)\(parts[2].after, privacy: .public)\
            \(parts[3].value, privacy: .private)\(parts[3].after, privacy: .public)
            """)
        }
    }
}
