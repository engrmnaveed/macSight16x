// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A program that runs whatever it is given: a shell, an interpreter or a launcher. What it runs cannot be told from
/// the program, so two scripts run by one interpreter look alike.
///
/// It is known by its file's name alone, from the list the registry refuses in a path rule (actors-and-agents §3). The
/// list names what is known and cannot be complete.
public enum ScriptRunner: Sendable, Hashable, CaseIterable {
    /// A shell, such as `zsh`.
    case shell
    /// An interpreter or a runtime, such as `python3`.
    case interpreter
    /// A program that only starts another, such as `env`, or that is many in one.
    case launcher

    /// The kind of runner the program at this path is, or `nil` if its file's name is on no list, or the path was cut.
    public init?(programAt path: ObservedString) {
        guard !path.isTruncated else { return nil }
        let bytes = path.untrusted.utf8
        let name = bytes.lastIndex(of: UInt8(ascii: "/")).map { bytes[bytes.index(after: $0)...] } ?? bytes[...]
        guard let listed = RegistryText.listedName(in: Array(name)) else { return nil }
        if RegistryText.shells.contains(listed) {
            self = .shell
        } else if RegistryText.launchers.contains(listed) {
            self = .launcher
        } else {
            self = .interpreter
        }
    }
}
