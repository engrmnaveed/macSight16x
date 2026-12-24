// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the modules the app may not import yet (`ImportRules.notYetInTheApp` and `AppImportCheck` in
// Scripts/check-imports.swift), read as a file of the app's. The check fails unless it refuses exactly the lines marked
// `expect` below, and unless every Sight module has a line here. This file is never built: no target or package
// includes Scripts/. Unmarked lines must pass, the import in a comment among them.

import AppKit
import Foundation
import SightActorsCore
import SightActorsSessions
import SightCapture
import SightCore
import SightDemo
import SightExplain
import SightFlows // expect: refused
import SightIPC
import SightNet
import SightPolicy
import SightPresentation
import SightSampling
import SightSamplingLive
import SightStore
import SightStoreCrashWriter
import SightUI
import SightUpdates
import SightVitals
import SwiftUI

// import SightFlows
