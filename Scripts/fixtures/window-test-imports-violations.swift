// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the test files that may import AppKit (`ImportRules.uiFileImports` and `FileImportCheck` in
// Scripts/check-imports.swift). The check reads this file twice over: as each of those test files, where it fails
// unless it refuses exactly the lines marked `expect: refused`; and as files the exceptions must not reach (the same
// name in another folder or package, another test file or a source of SightUI), where it must refuse the AppKit line as
// well.
// This file is never built: no target or package includes Scripts/. Unmarked lines must pass in every one of them.

import AppKit // expect: passes in the named files
import Charts // expect: refused
import Cocoa // expect: refused
import CoreText
import Foundation
import GRDB // expect: refused
import SightCore
import SightDemo // expect: refused
@testable import SightUI
import SwiftUI
import Testing
import UIKit // expect: refused
import class WebKit.WKWebView // expect: refused
