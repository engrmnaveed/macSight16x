// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the manifest dependency rule in Scripts/check-imports.swift (`DependencyCheck`), read as the
// library target of a fixture package whose manifest is in that script: it declares SightCore's product and nothing
// else. The rule fails unless it refuses exactly the lines marked `expect` below. This file is never built: no
// target or package includes Scripts/. Unmarked lines must pass: the target's own module, the declared module, system
// modules, and imports only in comments or strings.

@_spi(Fixture) public import SightPolicy // expect: refused
import FixtureKit
import Foundation
import GRDB // expect: refused
@preconcurrency import ProbeKit // expect: refused
import SightCore
import SightNet // expect: refused
import struct SightVitals.Sample // expect: refused
import Synchronization

/// import SightStore
/** import SightStore */
let fixtureText = """
import SightStore
"""
