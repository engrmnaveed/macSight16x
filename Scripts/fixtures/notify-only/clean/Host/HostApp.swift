// SPDX-License-Identifier: Apache-2.0

import AVFoundation
import ServiceManagement
import SwiftUI
import SystemExtensions

/// Made up: what the host may do. It reads its own bundle's identifier, asks for a permission, adds itself as a
/// startup item, and runs a button's action.
struct MadeView: View {
    let identifier = Bundle.main.bundleIdentifier

    var body: some View {
        Button("Add") {
            try? SMAppService.mainApp.register()
        }
        .onAppear(perform: ask)
    }

    func ask() {
        AVCaptureDevice.requestAccess(for: .video) { _ in }
    }
}

extension MadeView {
    func `name with words in it`() {}
}
