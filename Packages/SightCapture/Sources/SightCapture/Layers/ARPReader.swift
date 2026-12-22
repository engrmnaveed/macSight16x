// SPDX-License-Identifier: Apache-2.0

/// ARP, from RFC 826 ("Packet format"): the kinds and lengths of the two addresses, what the message does, and the
/// sender's and the target's addresses, each as long as the message says.
extension LayerDecoder {
    private static let ethernetHardware: UInt64 = 1
    private static let internetProtocol: UInt64 = 0x0800

    mutating func readARP(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        let hardwareType = try reader.number(2, .arp(.hardwareType))
        let protocolType = try reader.number(2, .arp(.protocolType))
        let hardwareLength = try reader.size(1, .arp(.hardwareLength))
        let protocolLength = try reader.size(1, .arp(.protocolLength))
        try reader.number(2, .arp(.operation))
        // The message ends with its addresses. What an Ethernet frame has after them is padding.
        try reader.setLength(8 + 2 * (hardwareLength + protocolLength))
        let isEthernet = hardwareType == Self.ethernetHardware && hardwareLength == 6
        let isInternet = protocolType == Self.internetProtocol && protocolLength == 4
        let names: [(hardware: LayerFieldName.ARP, protocol: LayerFieldName.ARP)] = [
            (.senderHardware, .senderProtocol), (.targetHardware, .targetProtocol),
        ]
        for name in names {
            if isEthernet {
                try reader.hardwareAddress(.arp(name.hardware))
            } else {
                try reader.bytes(hardwareLength, .arp(name.hardware))
            }
            if isInternet {
                try reader.address(.ipv4, .arp(name.protocol))
            } else {
                try reader.bytes(protocolLength, .arp(name.protocol))
            }
        }
        return nil
    }
}
