// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

public extension FirstRunFlow {
    /// The screen shown, as the window draws it, or `nil` when the window is not open.
    var page: FirstRunPage? {
        screen.map(page)
    }

    /// Any screen with its words: with the line that stands in the place of the choices where there are none to make,
    /// and in demo mode with its notice.
    private func page(_ screen: FirstRunScreen) -> FirstRunPage {
        let words = FirstRunWords(screen)
        return FirstRunPage(
            kind: FirstRunPage.Kind(screen),
            title: words.title,
            paragraphs: words.paragraphs,
            list: words.list.map { FirstRunPage.List(heading: $0.heading, lines: $0.lines) },
            meterRows: words.meterRows.isEmpty
                ? nil : FirstRunPage.MeterRows(label: FirstRunWords.meterLabel, names: words.meterRows),
            insteadOfChoices: screen == .menuBar && offer == .moveToApplications
                ? FirstRunWords.moveToApplications(getsUpdates: start.asksForUpdates) : nil,
            notes: words.notes,
            buttons: FirstRunPage.Buttons(back: words.back, forward: words.forward),
            step: FirstRunPage.Step(
                number: screen.number, count: FirstRunScreen.allCases.count, spoken: words.step
            ),
            notice: start.mode == .live ? nil : StatusItemText.demoModeNotice
        )
    }
}

private extension FirstRunPage.Kind {
    init(_ screen: FirstRunScreen) {
        self = switch screen {
        case .welcome: .welcome
        case .vitals: .vitals
        case .connections: .connections
        case .menuBar: .menuBar
        }
    }
}
