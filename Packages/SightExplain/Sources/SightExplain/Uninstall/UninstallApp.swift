// SPDX-License-Identifier: Apache-2.0

/// Whether Sight can move its own app to the Trash, looked up before the question is asked (M6-03), so that the
/// question never promises what cannot be done.
public enum UninstallApp: Sendable, Hashable, CaseIterable {
    /// It can, and the app is in the person's own home folder.
    case moves
    /// It can, and the app is where every account on this Mac opens it from, so all of them lose it.
    case movesForEveryAccount
    /// This account may not move it. Sight never asks for a password, so the app stays.
    case staysForThisAccount
    /// It runs from a place that can't be changed, such as a disk image.
    case staysReadOnly
    /// The disk it is on has no Trash, as a disk on the network may not.
    case staysWithoutTrash

    /// Whether the app can go to the Trash.
    public var canMove: Bool {
        switch self {
        case .moves, .movesForEveryAccount: true
        case .staysForThisAccount, .staysReadOnly, .staysWithoutTrash: false
        }
    }
}
