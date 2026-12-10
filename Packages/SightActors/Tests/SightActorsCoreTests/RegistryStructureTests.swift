// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
import SightCore
import Testing

/// The registry's side of the strict reader for data files, which moved to SightCore in M2-09: the limits the
/// registry gives it and the names it gives its refusals. The reader's own tests are in SightCore.
@Suite("The registry's use of the strict reader")
struct RegistryStructureTests {
    @Test func `the registry gives the reader its own five structural limits`() {
        #expect(RegistryLimits.structure == DataFileLimits(
            fileBytes: RegistryLimits.fileBytes,
            depth: RegistryLimits.depth,
            stringBytes: RegistryLimits.stringBytes,
            numberBytes: RegistryLimits.numberBytes,
            objectMembers: RegistryLimits.objectMembers
        ))
    }

    @Test func `the registry's limits are far below the reader's maximums, which so change nothing it reads`() {
        let structure = RegistryLimits.structure

        #expect(RegistryLimits.depth * 8 <= DataFileLimits.maximumDepth)
        #expect(RegistryLimits.objectMembers * 4 <= DataFileLimits.maximumObjectMembers)
        #expect([structure.fileBytes, structure.depth, structure.stringBytes, structure.numberBytes] == [
            RegistryLimits.fileBytes, RegistryLimits.depth, RegistryLimits.stringBytes, RegistryLimits.numberBytes,
        ])
        #expect(structure.objectMembers == RegistryLimits.objectMembers)
    }

    @Test(arguments: DataFileRefusal.allCases)
    func `each refusal of the reader is the registry's refusal of the same name`(_ structural: DataFileRefusal) {
        let refusal = RegistryRefusal(structural)

        #expect("\(refusal)" == "\(structural)")
        #expect(refusal.kind == (structural == .tooLarge ? .tooLarge : .malformed))
    }

    @Test func `no two refusals of the reader become one refusal of the registry`() {
        let mapped = Set(DataFileRefusal.allCases.map(RegistryRefusal.init))

        #expect(mapped.count == DataFileRefusal.allCases.count)
    }

    @Test func `the pass refuses a file one byte past the registry's size itself, as too large`() {
        /// The registry checks the size before the pass, so only a call to the pass reaches the pass's own check.
        func refusal(_ bytes: [UInt8]) -> RegistryRefusal? {
            do {
                _ = try StructuralPass.read(bytes)
                return nil
            } catch {
                return error
            }
        }
        let atLimit = [UInt8(ascii: "[")] + [UInt8](repeating: 0x20, count: RegistryLimits.fileBytes - 2)
            + [UInt8(ascii: "]")]

        #expect(refusal(atLimit) == nil)
        #expect(refusal(atLimit + [0x20]) == .tooLarge)
        #expect(refusal([UInt8](repeating: 0xFF, count: RegistryLimits.fileBytes + 1)) == .tooLarge)
    }
}
