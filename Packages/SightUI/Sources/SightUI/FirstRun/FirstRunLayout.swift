// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// Sizes of the first run's window that the frames state, and what follows from them (D1, D2 and D6; the frames'
/// `.onb` and `.steps`).
///
/// Everything else is a design-system token. A size only the frames' CSS had, off the spacing scale, is snapped to the
/// scale, as in Glance; each such difference is listed in docs/engineering/views.md §18.
public enum FirstRunLayout {
    /// The window, its title bar included: the content runs under it (`.onb`: 680 × 480).
    public static let size = CGSize(width: 680, height: 480)

    /// The footer, its line included (60 px).
    static let footerHeight: CGFloat = 60

    /// At the window's sides, and before the steps (40 px, `space-10`).
    static let side = SightSpacing.space10

    /// After the footer's last button (20 px, `space-5`).
    static let footerTrailing = SightSpacing.space5

    /// Between a title and its sentences, and between two sentences (12 px, `space-3`).
    static let sentenceSpacing = SightSpacing.space3

    /// Between a screen's parts (D1: 24 px, `space-6`; D6's 28 is off the scale and takes the same).
    static let partSpacing = SightSpacing.space6

    /// The most a sentence runs across (440 px).
    static let sentenceWidth: CGFloat = 440

    // MARK: Above each screen, the title bar included

    /// D1: 56 px.
    static let welcomeTop: CGFloat = 56
    /// D2: 44 px. Its two halves stand in the middle of what is under it.
    static let vitalsTop: CGFloat = 44
    /// D6: 52 px. The screen with no frame takes the same.
    static let top: CGFloat = 52

    // MARK: D1

    /// The most the title runs across. The frame allows 520 and has the browser make the two lines alike
    /// (`text-wrap: balance`), which SwiftUI cannot; at this width they break where the frame's do.
    static let welcomeTitleWidth: CGFloat = 400

    /// The mark's fixed pattern (design system §3): 3, 2, 4 and 1 cells lit from the top.
    static let mark = MeterPicture(cpu: 3, memory: 2, network: 4, agents: 1)

    /// The mark and the enlarged meter, as a multiple of the menu bar glyph: 64 pt (`.s64`).
    static let markMultiple: CGFloat = 4

    /// Between the mark and the name (16 px, `space-4`).
    static let markSpacing = SightSpacing.space4

    /// Under the small lines at the foot (24 px, `space-6`).
    static let notesBottom = SightSpacing.space6

    // MARK: D2

    /// Between the words and the vitals (20 px, `space-5`).
    static let vitalsSpacing = SightSpacing.space5

    // MARK: D6

    /// A row's name is as high as a row of the enlarged meter: a cell of 12 and a gap of 4 (16 px).
    static let meterRowHeight = (MeterPicture.BarGlyph.cell + MeterPicture.BarGlyph.gap) * markMultiple

    /// Between the enlarged meter and its rows' names (12 px, `space-3`).
    static let meterSpacing = SightSpacing.space3

    // MARK: The steps

    /// A step's dot, and the space between two (`.steps`: 6 px and 6 px).
    static let stepDot: CGFloat = 6

    // MARK: What Sight doesn't show (no frame)

    /// The cell before a line, as a multiple of the menu bar glyph's: 6 pt.
    static let listCellMultiple: CGFloat = 2
}
