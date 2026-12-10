// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A section header block: the start of a section, its byte order and what it says about where it was made.
///
/// Every section the reader returns is version 1.0, which is the only version the writer writes; a 1.2 section is
/// read as 1.0, as the specification asks. The header's section length is checked by the reader and not kept: the
/// writer streams and always writes it as not stated. All text is untrusted.
public struct PcapngSection: Sendable, Hashable, Codable {
    /// The byte order of every number in the section.
    public var byteOrder: PcapngByteOrder
    /// `shb_hardware`: the hardware the section was written on.
    public var hardware: ObservedString?
    /// `shb_os`: the operating system the section was written on.
    public var operatingSystem: ObservedString?
    /// `shb_userappl`: the application that wrote the section.
    public var application: ObservedString?
    /// `opt_comment`, in the order they appear.
    public var comments: [ObservedString]
    /// Custom options, in the order they appear.
    public var custom: [PcapngCustomOption]
    /// Options this package does not interpret, in the order they appear.
    public var others: [PcapngOption]

    /// A section header.
    public init(
        byteOrder: PcapngByteOrder,
        hardware: ObservedString? = nil,
        operatingSystem: ObservedString? = nil,
        application: ObservedString? = nil,
        comments: [ObservedString] = [],
        custom: [PcapngCustomOption] = [],
        others: [PcapngOption] = []
    ) {
        self.byteOrder = byteOrder
        self.hardware = hardware
        self.operatingSystem = operatingSystem
        self.application = application
        self.comments = comments
        self.custom = custom
        self.others = others
    }
}
