// SPDX-License-Identifier: Apache-2.0

import SwiftUI

extension EnvironmentValues {
    /// Whether the system's own controls are drawn. True in a window. Previews and frame checks set `false`: an image
    /// drawn by `ImageRenderer` cannot hold a control of AppKit's and puts a warning sign in its place
    /// (docs/engineering/views.md §17.5).
    @Entry var drawsSystemControls = true
}

/// A switch of a row in Settings (E1: `.tog`): the system's own, small, with `accent` as its color when it is on.
///
/// The system's gives the keyboard, VoiceOver, the setting that adds the on and off labels, and how a switch moves.
/// In an image an outline of its size stands in its place, neither on nor off.
struct SettingsSwitch: View {
    /// What the switch turns on, for VoiceOver.
    let label: String
    let isOn: Bool
    /// Asks for the other state. The switch shows what `isOn` says, whatever was asked for.
    let set: @MainActor (Bool) -> Void

    @Environment(\.drawsSystemControls) private var drawsSystemControls

    /// The small switch's size on macOS 27, which the stand-in takes.
    static let size = CGSize(width: 44, height: 20)

    var body: some View {
        if drawsSystemControls {
            Toggle(isOn: Binding(get: { isOn }, set: { set($0) })) {
                Text(verbatim: label)
            }
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
            .tint(SightColor.accent)
        } else {
            Capsule()
                .strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width)
                .frame(width: Self.size.width, height: Self.size.height)
        }
    }
}
