// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for third-party modules, and for the Sight modules that link them (`OutsideImportCheck` in
// Scripts/check-imports.swift): a line for each. The check reads this file as a source of every module under
// Packages/, as one of the network filter's, as one of any other extension's, as one of the app's, as one of its tests'
// and as one of the helper's. It fails unless it refuses every marked line, but those whose mark names the place it is
// read as: the module, or the folder. What code that runs as root may not import besides is in
// root-imports-violations.swift. This file is never built: no target or package includes Scripts/. Unmarked lines must
// pass in every one of them.

import Foundation
import GRDB // expect: passes in SightStore
import SightCore
import SightStore // expect: passes in SightStore, SightStoreCrashWriter, App, Tests/App
import SightUpdates // expect: passes in SightUpdates, App
import Sparkle // expect: passes in SightUpdates
