// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// Something about a permission (copy guide §3, from Permission use to Not visible), at a depth.
    ///
    /// - Permission use: "Zoom used your microphone for 43 min."; with a length not known, "Zoom used your
    ///   microphone."; with a length under a second, which the formatter would read "0 seconds" (§7 counts seconds
    ///   from one), the same as with a length not known (a proposal).
    /// - Permission granted: "Raycast was given Accessibility."
    /// - Inherited access: "Claude Code can read all your files through Terminal."; when the app's name holds a
    ///   bracket, which never stands beside "through" (the lead's ruling N4 on M2-10), "… through the app it runs in."
    /// - Unused grant: "Loom can use your camera and hasn't in 90 days."
    /// - Not visible: "Sight can see that Raycast has Accessibility, not what it does with it."
    ///
    /// At 4× each is the row's phrase beside the app, the 1× sentence without its subject ("Used your microphone for
    /// 43 min", B4); at 16× as at 4×. Words not in the guide or a frame are proposals (`PermissionKey`,
    /// `PermissionPhrase`). A permission is named only in fixed words, never with a name read from the system; the
    /// app and the agent are named as a connection's actor is (`Subject.actorPhrase`), and the app access is inherited
    /// through stands where a tool stands beside "through" (`NameSpan.Slot.tool`). Lengths of time come only from the
    /// formatter.
    static func permission(_ event: PermissionEvent, depth: Depth, context: SentenceContext) -> Sentence {
        let row = depth != .glance
        let actor = row ? "" : event.subject.actorPhrase(atStart: !event.isAboutVisibility, tool: nil, context: context)
        let kind = event.permission
        let formatter = context.formatter
        switch event.happening {
        case let .used(_, .known(length)) where length >= .seconds(1):
            let words = [PermissionPhrase.use(kind).text(), formatter.duration(length)]
            return Sentence(body: row ? PermissionKey.usedForRow.text(words[0], words[1])
                : PermissionKey.usedFor.text(actor, words[0], words[1]))
        case .used:
            let used = PermissionPhrase.use(kind).text()
            return Sentence(body: row ? PermissionKey.usedRow.text(used) : PermissionKey.used.text(actor, used))
        case .granted:
            let name = PermissionPhrase.name(kind).text()
            return Sentence(body: row ? PermissionKey.wasGivenRow.text(name) : PermissionKey.wasGiven.text(actor, name))
        case let .inherited(through):
            return Sentence(body: inherited(actor: actor, kind, through: through, row: row, context: context))
        case let .unused(length):
            let words = [PermissionPhrase.ability(kind).text(), formatter.duration(length)]
            return Sentence(body: row ? PermissionKey.unusedRow.text(words[0], words[1])
                : PermissionKey.unused.text(actor, words[0], words[1]))
        case .useNotVisible:
            let name = PermissionPhrase.name(kind).text()
            return Sentence(body: row ? PermissionKey.notVisibleRow.text(name)
                : PermissionKey.notVisible.text(actor, name))
        }
    }

    /// The words of an inherited access: the app named beside "through" when its name may stand there, otherwise "the
    /// app it runs in".
    private static func inherited(
        actor: String,
        _ kind: PermissionKind,
        through app: Subject,
        row: Bool,
        context: SentenceContext
    ) -> String {
        let ability = PermissionPhrase.ability(kind).text()
        guard !app.nameHoldsBracket else {
            return row ? PermissionKey.canThroughItsAppRow.text(ability)
                : PermissionKey.canThroughItsApp.text(actor, ability)
        }
        let name = app.actorPhrase(atStart: false, tool: nil, context: context, slot: .tool)
        return row ? PermissionKey.canThroughRow.text(ability, name) : PermissionKey.canThrough.text(
            actor,
            ability,
            name
        )
    }
}

private extension PermissionEvent {
    /// Whether the sentence is Sight's about what it can see, which names the app inside it rather than at its start.
    var isAboutVisibility: Bool {
        if case .useNotVisible = happening {
            true
        } else {
            false
        }
    }
}
