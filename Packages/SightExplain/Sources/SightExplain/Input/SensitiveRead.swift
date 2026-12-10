// SPDX-License-Identifier: Apache-2.0

import Foundation

/// An agent read something a person keeps secret (copy guide §3, Sensitive read): who, what, and when.
///
/// It says that a read happened and what kind of thing it was. It carries no path, no file content and no value
/// (hard rule 5). It is not `Codable`: it is made again from the file-access records of M5.
public struct SensitiveRead: Sendable, Equatable {
    /// The agent that read it.
    public let subject: Subject

    /// What it read.
    public let thing: SensitiveThing

    /// When it read it.
    public let time: Date

    /// Makes a sensitive read.
    public init(subject: Subject, thing: SensitiveThing, time: Date) {
        self.subject = subject
        self.thing = thing
        self.time = time
    }
}

extension SensitiveRead: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<sensitive read>"
}
