// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy
import Testing

/// Refusals of fields that only some kinds of record use: names an entry, a class or a grant gives must be in the
/// written form, an agent in a project must be an agent with no session fields, anywhere names no key, a class block
/// sets no flag, and a service lists each port range once and in order.
@Suite("Table decoder: refusals of fields")
struct TableDecoderFieldTests {
    @Test func `a class or a grant that names a name only observed, not written, is refused`() throws {
        let patch = Patch()
        let observedOnly = try UInt32(#require(patch.place(of: .name, "build_cache.example")))
        // The class name record whose place keeps the classes in order once it names the observed name.
        let names = (0 ..< patch.section(.classes).count).filter { patch.u8(patch.record(.classes, $0)) == 1 }
        let record = try #require(names.first { patch.u32(patch.record(.classes, $0) + 8) > observedOnly }
            ?? names.last)
        #expect(Patch.sealed { $0.set32($0.record(.classes, record) + 8, observedOnly) }
            == .referenceNotValid(.classes))
        let hostGrant = try #require((0 ..< patch.section(.grants).count)
            .first { patch.u8(patch.record(.grants, $0) + 19) == 1 })
        #expect(Patch.sealed { $0.set32($0.record(.grants, hostGrant) + 56, observedOnly) }
            == .referenceNotValid(.grants))
    }

    @Test func `a rule for an agent in a project names an agent, with no session fields`() throws {
        let patch = Patch()
        let app = try #require(patch.actor(kind: 2))
        let rule = try #require((0 ..< patch.section(.rules).count)
            .first { patch.u8(patch.record(.rules, $0) + 16) == 2 })
        #expect(Patch.sealed { $0.set32($0.record(.rules, rule) + 20, UInt32(app)) } == .referenceNotValid(.rules))
        #expect(Patch.sealed { $0.set32($0.record(.rules, rule) + 24, 1) } == .paddingNotZero(.rules))
        #expect(Patch.sealed { $0.set8($0.record(.rules, rule) + 19, 1) } == .paddingNotZero(.rules))
    }

    @Test func `anywhere names no key, a class block sets no flag, and a service lists each port range once`()
        throws
    {
        let patch = Patch()
        let anywhere = try #require((0 ..< patch.section(.groupEntries).count)
            .first { patch.u8(patch.record(.groupEntries, $0) + 4) == 1 })
        #expect(Patch.sealed { $0.set32($0.record(.groupEntries, anywhere), 1) } == .paddingNotZero(.groupEntries))
        let block = try #require((0 ..< patch.section(.classes).count)
            .first { patch.u8(patch.record(.classes, $0)) == 2 })
        #expect(Patch.sealed { $0.set8($0.record(.classes, block) + 1, 1) } == .unknownValue(.classes))
        let service = try #require((0 ..< patch.section(.services).count)
            .first { patch.u8(patch.record(.services, $0) + 9) == 1 })
        let start = patch.record(.services, service)
        // The one range listed twice, then a second range before the first.
        #expect(Patch.sealed { patch in
            patch.set8(start + 9, 2)
            patch.set32(start + 16, patch.u32(start + 12))
        } == .portsNotValid(.services))
        #expect(Patch.sealed { patch in
            patch.set8(start + 9, 2)
            patch.set16(start + 16, 1)
            patch.set16(start + 18, 1)
        } == .portsNotValid(.services))
    }
}
