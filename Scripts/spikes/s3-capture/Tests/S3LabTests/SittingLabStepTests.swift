// SPDX-License-Identifier: Apache-2.0

@testable import S3Lab
import S3TestSupport
import Testing

/// The lines of the sittings' pages that start `s3-lab`. Nothing of them is run.
struct SittingLabStepTests {
    @Test(arguments: ["SITTING-1.md", "SITTING-2.md"])
    func `s3-lab takes every line that starts it`(page: String) throws {
        let uses = try SittingSteps(page: page).arguments(of: "s3-lab")
        #expect(uses.count > 4)
        for arguments in uses {
            #expect(LabArguments.parse(arguments) != nil, "\(arguments)")
        }
    }

    /// The page tells the owner how often each runs, and the owner's yes is to that.
    @Test func `sitting 2 starts the lab as often as its page says`() throws {
        let steps = try SittingSteps(page: "SITTING-2.md")
        let uses = steps.arguments(of: "s3-lab")
        #expect(uses.count { $0.first == "known" } == 4 && uses.count { $0.first == "load" } == 8)
        #expect(steps.text.contains("| `s3-lab` itself | 4 times `known`, two of them at once, and 8 times `load` |"))
        #expect(steps.lines.count { $0.text.contains("sudo /usr/sbin/tcpdump") } == 10)
        #expect(steps.text.contains("Apple's `tcpdump`, which the owner starts ten times"))
    }
}
