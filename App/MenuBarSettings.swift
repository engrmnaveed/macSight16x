// SPDX-License-Identifier: Apache-2.0

import SightPresentation
import SightUI
import SwiftUI

/// The Menu bar tab, joined to the choices. The meter in the menu bar follows them by itself (`MeterFeed.follow(_:)`).
struct MenuBarSettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        MenuBarSettingsView(meter: $settings.meter, pace: $settings.meterPace)
    }
}
