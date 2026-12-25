// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for what SightSampling's tests may import and its sources may not (`ImportRules.testImports` and
// `TestImportCheck` in Scripts/check-imports.swift). Its tests import SightActorsSessions. Its sources do not, nor does
// anything of SightSamplingLive, and nothing of SightActorsSessions imports SightSampling. The check reads this file as
// a source and as a test of each of the three, and fails unless it refuses each line in exactly the places the line
// names. This file is never built: no target or package includes Scripts/. Unmarked lines must pass in every one of
// them.

import Foundation
import SightActorsCore
import SightActorsSessions // refused in SightSampling's sources, SightSamplingLive's sources, SightSamplingLive's tests
import SightCore
@testable import SightSampling // refused in SightActorsSessions's sources, SightActorsSessions's tests
import Testing
