// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightSampling rule in Scripts/check-imports.swift, which fails unless it refuses exactly
// the lines marked `expect` below. This file is never built: no target or package includes Scripts/. Unmarked lines
// must pass: the modules the pass may import, and imports only in comments or strings.

import Darwin // expect: refused
@preconcurrency import Dispatch // expect: refused
import Foundation
import os.log // expect: refused
import SightActorsCore
import SightCore
import SightNet
import SightStore // expect: refused
@testable import SightVitals // expect: refused
import struct Synchronization.Mutex // expect: refused

// import Darwin
/* import Darwin */

let example = """
import Darwin
"""
