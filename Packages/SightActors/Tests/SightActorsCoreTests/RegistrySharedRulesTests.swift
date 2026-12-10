// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
import SightCore
import Testing

/// The registry's side of the rules every kind of data file shares, which moved to SightCore in M2-09 (the fields of
/// an object, keys, text shown to people, whole numbers, the placeholder and the day): the names it gives the
/// refusals and the lengths it passes. The rules' own tests are in SightCore.
@Suite("The registry's use of the shared rules for data files")
struct RegistrySharedRulesTests {
    @Test(arguments: DataFileFieldRefusal.allCases)
    func `each refusal of the fields is the registry's refusal of the same name`(_ field: DataFileFieldRefusal) {
        let refusal = RegistryRefusal(field)

        #expect("\(refusal)" == "\(field)")
        #expect(refusal.kind == .malformed)
    }

    @Test func `no two refusals of the fields become one refusal of the registry`() {
        #expect(Set(DataFileFieldRefusal.allCases.map(RegistryRefusal.init)).count == DataFileFieldRefusal.allCases
            .count)
    }

    @Test func `the registry passes its own lengths: 64 bytes for a key, a name and a vendor`() {
        let atLimit = String(repeating: "a", count: 64)

        #expect(RegistryText.isKey(atLimit))
        #expect(!RegistryText.isKey(atLimit + "a"))
        #expect(RegistryText.isDisplayText(atLimit))
        #expect(!RegistryText.isDisplayText(atLimit + "a"))
        #expect(RegistryLimits.keyBytes == 64)
        #expect(RegistryLimits.displayBytes == 64)
    }

    @Test func `the registry's day is the day every data file gives`() {
        #expect(RegistryDate.self == DataFileDate.self)
        #expect(AgentRegistry.empty.updated == DataFileDate.earliest)
    }
}
