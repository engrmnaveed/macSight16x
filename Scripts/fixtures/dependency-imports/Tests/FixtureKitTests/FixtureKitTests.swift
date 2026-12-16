// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the manifest dependency rule in Scripts/check-imports.swift (`DependencyCheck`), read as the
// test target of a fixture package whose manifest is in that script: it declares the library target, FixtureKit, and
// nothing else. A test target must declare what it imports itself, even a module its library depends on. The rule
// fails unless it refuses exactly the lines marked `expect` below. This file is never built.

@testable import FixtureKit
import SightCore // expect: refused
@testable import SightNet // expect: refused
import Testing
