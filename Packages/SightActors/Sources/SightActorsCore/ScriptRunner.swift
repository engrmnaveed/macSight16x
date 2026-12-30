// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A program that runs whatever it is given: a shell, an interpreter or a launcher. What it runs cannot be told from
/// the program, so two scripts run by one interpreter look alike.
///
/// It is known by its name alone, from the list the registry refuses in a path rule (actors-and-agents §3): its file's,
/// or the one it was signed under. The list names what is known and cannot be complete.
public enum ScriptRunner: Sendable, Hashable, CaseIterable {
    /// A shell, such as `zsh`.
    case shell
    /// An interpreter or a runtime, such as `python3`.
    case interpreter
    /// A program that only starts another, such as `env`, or that is many in one.
    case launcher

    /// The kind of runner the program a process runs is, by its file's name or else by what it is signed as, or `nil`
    /// if neither is on a list. One signed under an identifier that is on no list, and given a name that is on none, is
    /// not known for what it is.
    public init?(of process: ObservedProcess) {
        self.init(at: process.executablePath, signing: process.signing)
    }

    /// The same of a process that hosts a session.
    public init?(of host: HostProcess) {
        self.init(at: host.executablePath, signing: host.signing)
    }

    private init?(at path: Observed<ObservedString>, signing: Observed<SigningIdentity>) {
        if case let .known(path) = path, let runner = ScriptRunner(programAt: path) {
            self = runner
            return
        }
        guard case let .known(signing) = signing else { return nil }
        self.init(signedAs: signing)
    }

    /// The kind of runner a program is by the identifier it was signed under, or `nil` if that is on no list.
    ///
    /// A file given another name keeps its signature, and the interpreters read so far, `node` and `python3` as an app
    /// ships them, are signed under those very names (actors-and-agents §5). Only a signature anchored to Apple that is
    /// not ad hoc says so: in any other the identifier is what anyone wrote there.
    init?(signedAs signing: SigningIdentity) {
        guard signing.validity == .anchoredToApple, !signing.isAdHoc,
              let identifier = signing.signingIdentifier, !identifier.isTruncated
        else { return nil }
        self.init(named: Array(identifier.untrusted.utf8))
    }

    /// The kind of runner the program at this path is, or `nil` if its file's name is on no list, or the path was cut.
    public init?(programAt path: ObservedString) {
        guard !path.isTruncated else { return nil }
        let bytes = path.untrusted.utf8
        let name = bytes.lastIndex(of: UInt8(ascii: "/")).map { bytes[bytes.index(after: $0)...] } ?? bytes[...]
        self.init(named: Array(name))
    }

    /// The kind of runner a name stands for, a version aside, or `nil` if it is on no list.
    private init?(named name: [UInt8]) {
        guard let listed = RegistryText.listedName(in: name) else { return nil }
        if RegistryText.shells.contains(listed) {
            self = .shell
        } else if RegistryText.launchers.contains(listed) {
            self = .launcher
        } else {
            self = .interpreter
        }
    }
}
