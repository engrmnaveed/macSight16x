// SPDX-License-Identifier: Apache-2.0

/// The path diagram at the top of the connection inspector (B10): the actor, the process, the host, and the address
/// and port, with the policy's word on the line between them.
///
/// It says what the fields beneath it say, in the same words. Another account's connection has no process node: its
/// program is not shown (`../decisions.md` #62 a).
public struct InspectorPath: Sendable, Hashable {
    /// One node: what it names and the smaller line beneath.
    public struct Node: Sendable, Hashable {
        /// What the node names: "curl".
        public let title: Sentence

        /// What stands beneath it: "PID 48213", "name", or `nil` when nothing does.
        public let caption: Sentence?

        /// Whether the title says a fact, as `InspectorField.Line.isKnown`.
        public let isKnown: Bool

        init(_ title: Sentence, caption: String?, isKnown: Bool = true) {
            self.title = title
            self.caption = caption.map { Sentence(body: $0) }
            self.isKnown = isKnown
        }
    }

    /// Who made the connection, over the project its session works in.
    public let actor: Node

    /// The process that made it, over its identifier, or `nil` for another account's connection.
    public let process: Node?

    /// The host.
    public let host: Node

    /// The address and port.
    public let address: Node

    /// What the policy did with the connection.
    public let verdict: VerdictWord

    /// The diagram's nodes in the order a connection passes them.
    public var nodes: [Node] {
        [actor, process, host, address].compactMap(\.self)
    }

    init?(_ wording: InspectorWording) {
        guard let verdict = VerdictWord(wording.burst) else { return nil }
        self.verdict = verdict
        actor = wording.actorNode
        process = wording.isAnotherAccounts ? nil : wording.processNode
        let host = wording.host
        self.host = Node(host.text, caption: InspectorKey.nameCaption.text(), isKnown: host.isKnown)
        let farEnd = wording.farEnd
        address = Node(
            Sentence(body: farEnd ?? RowKey.notKnown.text()),
            caption: InspectorKey.addressCaption.text(),
            isKnown: farEnd != nil
        )
    }
}

private extension InspectorWording {
    var actorNode: InspectorPath.Node {
        guard !isAnotherAccounts else {
            return .init(Sentence(body: RowKey.anotherAccount.text()), caption: nil)
        }
        var project: String?
        if case let .known(session) = inspection.session, case let .known(name) = session.project {
            project = SentenceName(observed: name, reserved: context.reserved).placedAlone(.project)
        }
        return .init(Sentence.connectionActor(burst, context: context), caption: project)
    }

    var processNode: InspectorPath.Node {
        guard let maker else { return .init(Sentence(body: RowKey.notKnown.text()), caption: nil, isKnown: false) }
        let name = name(of: maker, atStart: true)
        return .init(
            Sentence(body: name ?? RowKey.notKnown.text()),
            caption: InspectorKey.pidNumber.text(processID(maker)),
            isKnown: name != nil
        )
    }
}
