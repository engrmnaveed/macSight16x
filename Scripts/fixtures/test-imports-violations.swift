// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for what a module's tests may import and its sources may not (`ImportRules.testImports` and
// `TestImportCheck` in Scripts/check-imports.swift). SightStore's tests import SightExplain and SightDemo. Its sources
// import neither, and nothing of those two imports SightStore. The check reads this file as a source and as a test of
// each of the three, and fails unless it refuses each line in exactly the places the line names. This file is never
// built: no target or package includes Scripts/. Unmarked lines must pass in every one of them.

import Foundation
import SightCore
@testable import SightDemo // refused in SightStore's sources, SightExplain's sources, SightExplain's tests
import SightExplain // refused in SightStore's sources
import SightFlows
import SightNet
import SightStore // refused in SightExplain's sources, SightExplain's tests, SightDemo's sources, SightDemo's tests
import Testing
