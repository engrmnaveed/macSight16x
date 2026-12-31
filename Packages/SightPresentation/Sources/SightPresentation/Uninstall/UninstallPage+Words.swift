// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

/// What a button or dismissal tells the app. A late dismissal of the question cannot cancel a later wait.
public enum UninstallPress: Sendable, Hashable {
    case answer(UninstallQuestion.Answer)
    case cancel
    case notice(UninstallNotice.Action)
    case closeNotice
}

public extension UninstallRow {
    /// The row's words for this release.
    init() {
        self.init(
            heading: UninstallText.heading, title: UninstallText.rowTitle,
            caption: UninstallText.rowCaption, button: UninstallText.rowButton
        )
    }
}

public extension UninstallPage where Action == UninstallPress {
    /// The question, including the two choices that can't be taken in demo mode.
    init(_ question: UninstallQuestion) {
        self.init(
            title: question.title, lines: question.lines, caption: question.note,
            buttons: question.choices.map { choice in
                let style: UninstallButtonStyle = switch choice.answer {
                case .deleteData: .delete
                case .keepData: .plain
                case .cancel: .cancel
                }
                return Button(
                    choice.label, action: .answer(choice.answer), style: style,
                    consequence: choice.consequence, enabled: choice.isOffered
                )
            },
            dismiss: .answer(.cancel)
        )
    }

    /// While the uninstall can still be cancelled the question's last button stays.
    init(preparing progress: UninstallProgress?, question: UninstallQuestion) {
        self.init(
            title: progress?.text,
            buttons: question.choices.filter { $0.answer == .cancel }.map {
                Button($0.label, action: .cancel, style: .cancel)
            },
            dismiss: .cancel
        )
    }

    /// For the last window this takes only a notice already made, even after the app has moved.
    init(_ notice: UninstallNotice) {
        let buttons = notice.buttons.map { button in
            let style: UninstallButtonStyle = switch button.action {
            case .cancel: .cancel
            case .ok, .quit, .done: .prominent
            case .openLoginItems, .showInFinder: .plain
            }
            return Button(button.label, action: .notice(button.action), style: style)
        }
        let stopped = notice.buttons.contains { $0.action == .quit || $0.action == .done }
        self.init(
            title: notice.title, lines: notice.lines, paths: notice.paths, caption: notice.caption,
            buttons: buttons, dismiss: stopped ? nil : .closeNotice
        )
    }
}
