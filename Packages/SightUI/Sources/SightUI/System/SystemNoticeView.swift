// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A thing System says once at the top, in neutral color (F7: `.banner`): `surface-2`, `radius-md` corners, a sentence
/// and, where there is something to do, one button. Offline is the Mac's state, not a fault: "This Mac is offline.
/// Vitals keep running." The button is drawn only when the caller gives something for it to do.
struct SystemNoticeView: View {
    let notice: SystemNotice
    let onTurnOn: (@MainActor () -> Void)?

    var body: some View {
        HStack(spacing: SightSpacing.space2) {
            Text(verbatim: sentence)
                .sightType(style)
                .foregroundStyle(SightColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if notice == .protectionOff, let onTurnOn {
                Button(SystemText.turnOn, action: onTurnOn)
                    .buttonStyle(.sightPlain)
            }
        }
        .padding(SystemLayout.noticePadding)
        .frame(maxWidth: .infinity, minHeight: SystemLayout.noticeHeight, alignment: .leading)
        .background(SightColor.surface2, in: RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous))
        .accessibilityElement(children: .contain)
        .frameProbe("notice")
    }

    /// The notice's sentence.
    private var sentence: String {
        switch notice {
        case .offline: SystemText.offline
        case .protectionOff: SystemText.protectionOff
        }
    }

    /// Offline is said in `body`; the sentence that has a button beside it in `caption` (F7).
    private var style: TypeStyle {
        notice == .protectionOff ? .caption : .body
    }
}
