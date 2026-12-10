// SPDX-License-Identifier: Apache-2.0

/// One block of addresses that makes up an address class (`AddressClass.blocks`): its first address and how many
/// leading bits an address shares with it.
public struct AddressClassBlock: Sendable, Hashable {
    /// The block's first address. Its bits past `length` are zero.
    public let first: InternetAddress

    /// How many leading bits an address in the block shares with `first`.
    public let length: UInt8

    /// The class an address in the block has.
    public let addressClass: AddressClass

    /// Whether the block holds an address, read as it is: the caller reads an IPv4-mapped address as IPv4 first.
    func contains(_ address: InternetAddress) -> Bool {
        address.hasPrefix(first, length: length)
    }
}
