// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for code that runs as root (`RootCodeCheck` in Scripts/check-imports.swift). The check reads this
// file as a source of each folder of such code: the network filter, any other extension and the helper. It fails unless
// it refuses exactly the marked lines in each.
// This file is never built: no target or package includes Scripts/. The layout is part of the mistakes, so neither the
// formatter nor the linter may mend it.
// swiftformat:disable all
// swiftlint:disable duplicate_imports

import Foundation
import Security
import SightCore
import SightNet
import GRDB // expect: refused
import SightStore // expect: refused
import SightUpdates // expect: refused
import Sparkle // expect: refused

// A module nobody here has heard of, and one of ours that is on no list.
import FixtureKit // expect: refused
import SightFixture // expect: refused

// The same, written so that a reader of lines misses them.
/* a comment */ import Sparkle // expect: refused
import Dispatch; import Sparkle // expect: refused
@_exported import GRDB // expect: refused
@preconcurrency internal import FixtureKit // expect: refused
import struct Sparkle.Fixture // expect: refused
import `Sparkle` // expect: refused
import
Sparkle // expect: refused
let fixture = 1 import Sparkle // expect: refused
// swiftlint:enable duplicate_imports

// Neither is an import: import Sparkle
let text = "import Sparkle"
