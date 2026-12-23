// SPDX-License-Identifier: Apache-2.0

/// Reads the fan keys over one connection to the System Management Controller, for as long as macOS lets it. Once a
/// call is refused, the reader is of no more use, and another is made.
///
/// A key is first asked how its value is laid out, once for each connection. One that is missing, or laid out in a way
/// the project does not know, gives no value.
struct FanReader: Sendable {
    /// The class of the controller's driver.
    private static let driverClass = "AppleSMC"

    private let send: SMCConnection.Sender
    /// The keys found to be laid out as the project knows them.
    private var known: Set<FanKey> = []

    /// Opens a connection.
    init(from open: SMCConnection.Opener) throws(SMCFailure) {
        send = try open(Self.driverClass)
    }

    /// Asks something over the connection of `kept`, or over a new one when there is none. Gives the answer, and the
    /// reader to ask next time: none after a refusal, which closes the connection.
    static func ask<Value>(
        _ kept: FanReader?,
        orOpen open: SMCConnection.Opener,
        for question: (inout FanReader) throws(SMCFailure) -> Value
    ) -> (answer: Result<Value, SMCFailure>, reader: FanReader?) {
        do throws(SMCFailure) {
            var reader = if let kept {
                kept
            } else {
                try FanReader(from: open)
            }
            let value = try question(&reader)
            return (.success(value), reader)
        } catch {
            return (.failure(error), nil)
        }
    }

    /// How many fans the Mac has, or `nil` when the controller does not say, or says a number that cannot be right.
    mutating func count() throws(SMCFailure) -> Int? {
        guard let value = try value(of: FanKey.count), value <= Double(FanKey.fans.count) else { return nil }
        return Int(value)
    }

    /// The speed of each of the first `count` fans, in order.
    mutating func speeds(of count: Int) throws(SMCFailure) -> [Double?] {
        var speeds: [Double?] = []
        for fan in FanKey.fans.prefix(count) {
            try speeds.append(value(of: fan.speed).flatMap(FanFigures.speed))
        }
        return speeds
    }

    /// The limits of each of the first `count` fans, in order.
    mutating func limits(of count: Int) throws(SMCFailure) -> [FanFacts.Fan] {
        var limits: [FanFacts.Fan] = []
        for fan in FanKey.fans.prefix(count) {
            try limits.append(FanFigures.limits(
                ofFan: fan.index, minimum: value(of: fan.minimum), maximum: value(of: fan.maximum)
            ))
        }
        return limits
    }

    private mutating func value(of key: FanKey) throws(SMCFailure) -> Double? {
        if !known.contains(key) {
            guard let answer = try SMCReply(send(.layout(of: key))), answer.says(key.layout) else { return nil }
            known.insert(key)
        }
        return try SMCReply(send(.value(of: key)))?.value(key.layout)
    }
}
