// SPDX-License-Identifier: Apache-2.0

/// The day a registry file says it was updated. It is shown to people and never compared with a clock: the
/// sequence alone orders files.
public struct RegistryDate: Sendable, Hashable, Comparable {
    /// The year, 1970 to 9999.
    public let year: Int
    /// The month, 1 to 12.
    public let month: Int
    /// The day of the month.
    public let day: Int

    /// Reads a day written `YYYY-MM-DD`, or `nil` if the text is anything else or no such day exists.
    init?(text: String) {
        let bytes = Array(text.utf8)
        guard bytes.count == 10, bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-"),
              let year = Self.number(bytes[0 ..< 4]),
              let month = Self.number(bytes[5 ..< 7]),
              let day = Self.number(bytes[8 ..< 10]),
              (1970 ... 9999).contains(year), (1 ... 12).contains(month),
              (1 ... Self.days(inMonth: month, of: year)).contains(day)
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// 1 January 1970, the earliest day a file may give. The registry that lists nothing gives it as a placeholder,
    /// since it comes from no file (`AgentMatcher.empty`); a real file may give the same day, so it is never shown
    /// for that registry.
    static let earliest = RegistryDate(year: 1970, month: 1, day: 1)

    private init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Orders days by year, then month, then day.
    public static func < (lhs: RegistryDate, rhs: RegistryDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private static func number(_ digits: ArraySlice<UInt8>) -> Int? {
        var value = 0
        for byte in digits {
            guard (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte) else { return nil }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return value
    }

    /// The days in a month of the Gregorian calendar.
    private static func days(inMonth month: Int, of year: Int) -> Int {
        switch month {
        case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }
}
