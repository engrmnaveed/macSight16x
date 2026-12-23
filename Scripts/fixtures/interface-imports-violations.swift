// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the interface frameworks (`ImportRules.uiFrameworks` and `InterfaceImportCheck` in
// Scripts/check-imports.swift), one line for each. The check reads this file as a source of every module under
// Packages/, as one of the network filter's and as one of the app's and the helper's. It fails unless it refuses every
// marked line, but those whose mark names the place it is read as.
// This file is never built: no target or package includes Scripts/. Unmarked lines must pass in every one of them.

import AppKit // expect: passes in the app
import Charts // expect: passes in the app
import Cocoa // expect: passes in the app
import CoreText // expect: passes in SightUI
import Foundation
import SightCore
import SwiftUI // expect: passes in SightUI, passes in the app
import UIKit // expect: passes in the app
import WebKit // expect: passes in the app
