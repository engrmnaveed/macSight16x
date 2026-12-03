// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-logging.swift, which fails unless it reports exactly the lines marked
// `expect` below. This file is never built: no target or package includes Scripts/. Unmarked lines must pass.
// Inside a multi-line string the mark is part of the string's text; the check reads marks from the raw file.

import os
import SightCore

private let log = SightLog(.net)
private let direct = Logger(subsystem: "com.example.fixture", category: "Fixture") // expect: direct-log

func report(host: ObservedString, count: Int) {
    // Writing to the log or to standard output without the facade.
    print("Connected to \(host.untrusted)") // expect: direct-log
    Swift.print(count) // expect: direct-log
    debugPrint(count) // expect: direct-log
    dump(host) // expect: direct-log
    NSLog("Connected to %@", host.untrusted) // expect: direct-log
    os_log("Connected") // expect: direct-log
    OSLog.default.isEnabled(type: .info) // expect: direct-log

    // Making observed text public, directly or through the facade.
    direct.info("Connected to \(host.untrusted, privacy: .public)") // expect: public-observed
    log.info("Connected to \(host.untrusted, privacy: .public)") // expect: public-observed
    log.info(#"Connected to \#(host.untrusted.lowercased(), privacy: .public)"#) // expect: public-observed
    log.error(
        """
        Lost \(host.untrusted, privacy: .public) // expect: public-observed
        """
    )

    // Correct: values are private unless made public, and words in comments and messages are not calls.
    log.info("Connected to \(host) after \(count, privacy: .public) attempts")
    log.info("Connected to \(host.untrusted) with print(\"text in a message\") and os_log")
    log.notice(#"In a raw string \(host.untrusted, privacy: .public) is text, not an interpolation"#)
    // print(count), NSLog and Logger in a comment are not calls.
    /* dump(host) in a block comment is not a call either. */
    log.debug("Retried \(count, privacy: .public) times")
}

// Declaring text public.
extension ObservedString: PubliclyLoggable {} // expect: public-text-type
extension Swift.Substring: @retroactive PubliclyLoggable {} // expect: public-text-type

// Correct: one of our own fixed cases, declared public on purpose.
enum Phase: String, PubliclyLoggable {
    case starting
}
