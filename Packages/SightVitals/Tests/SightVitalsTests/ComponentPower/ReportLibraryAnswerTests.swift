// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// What `ReportLibrary` makes of what the library's functions give. No header says what that is, so an answer of
/// another type is one a macOS release could bring: the app is then without these figures, and does not end.
///
/// The functions here are made up. Nothing asks this Mac's library for anything.
@Suite(.timeLimit(.minutes(10)))
struct ReportLibraryAnswerTests {
    /// One function that gives something else than the project expects, and why there are no figures then.
    struct Oddity: CustomTestStringConvertible {
        let testDescription: String
        let change: MadeUpLibrary.Functions
        let failure: ReportFailure
    }

    static let oddities = [
        Oddity(testDescription: "no list", change: .copyChannels { _, _, _, _, _ in nil }, failure: .noChannels),
        Oddity(
            testDescription: "a list that is an array",
            change: .copyChannels { _, _, _, _, _ in MadeUpLibrary.given(NSArray(object: "CPU Energy")) },
            failure: .noChannels
        ),
        Oddity(
            testDescription: "a list that is a text",
            change: .copyChannels { _, _, _, _, _ in MadeUpLibrary.given(NSString("CPU Energy")) },
            failure: .noChannels
        ),
        Oddity(
            testDescription: "a list whose channels are a text",
            change: .copyChannels { _, _, _, _, _ in MadeUpLibrary.given(MadeUpLibrary.list(of: NSString("CPU"))) },
            failure: .noChannels
        ),
        Oddity(
            testDescription: "a list whose channels are numbers",
            change: .copyChannels { _, _, _, _, _ in MadeUpLibrary.given(MadeUpLibrary.list(of: NSArray(object: 5))) },
            failure: .noChannels
        ),
        Oddity(testDescription: "no group", change: .channelGroup { _ in nil }, failure: .noChannels),
        Oddity(
            testDescription: "a group that is a number", change: .channelGroup { _ in MadeUpLibrary.number },
            failure: .noChannels
        ),
        Oddity(testDescription: "no name", change: .channelName { _ in nil }, failure: .noChannels),
        Oddity(
            testDescription: "a name that is a number", change: .channelName { _ in MadeUpLibrary.number },
            failure: .noChannels
        ),
        Oddity(
            testDescription: "no subscription",
            change: .createSubscription { _, _, answer, _, _ in
                answer.pointee = MadeUpLibrary.given(MadeUpLibrary.channels)
                return nil
            },
            failure: .refused
        ),
        Oddity(
            testDescription: "a subscription to nothing",
            change: .createSubscription { _, _, _, _, _ in MadeUpLibrary.given(NSObject()) }, failure: .refused
        ),
        Oddity(
            testDescription: "a subscription to an array",
            change: .createSubscription { _, _, answer, _, _ in
                answer.pointee = MadeUpLibrary.given(NSArray(object: "CPU Energy"))
                return MadeUpLibrary.given(NSObject())
            },
            failure: .refused
        ),
        Oddity(testDescription: "no report", change: .createSamples { _, _, _ in nil }, failure: .refused),
        Oddity(
            testDescription: "a report that is an array",
            change: .createSamples { _, _, _ in MadeUpLibrary.given(NSArray(object: "CPU Energy")) }, failure: .refused
        ),
        Oddity(
            testDescription: "a report whose channels are a text",
            change: .createSamples { _, _, _ in MadeUpLibrary.given(MadeUpLibrary.list(of: NSString("CPU"))) },
            failure: .noFigures
        ),
        Oddity(testDescription: "no unit", change: .channelUnit { _ in nil }, failure: .noFigures),
        Oddity(
            testDescription: "a unit that is a number", change: .channelUnit { _ in MadeUpLibrary.number },
            failure: .noFigures
        ),
    ]

    static func opener(_ functions: ReportFunctions) -> ReportLibrary.Opener {
        { group, isWanted throws(ReportFailure) in
            try ReportLibrary.subscribe(to: group, where: isWanted, through: functions)
        }
    }

    @Test(arguments: oddities)
    func `an answer of another type leaves the app without these figures, says why, and never ends it`(
        _ oddity: Oddity
    ) async throws {
        let functions = try #require(MadeUpLibrary.functions(with: oddity.change))
        #expect(throws: oddity.failure) { try EnergySubscription(from: Self.opener(functions)) }
        let source = ComponentPowerSource(subscribe: Self.opener(functions))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `answers of the expected types give the channels wanted, as they are`() throws {
        let functions = try #require(MadeUpLibrary.functions())
        let read = try ReportLibrary.subscribe(to: "Energy Model", where: { $0 != "GPU Energy" }, through: functions)
        #expect(read() == [
            ReportedChannel(name: "CPU Energy", unit: "mJ", value: 7),
            ReportedChannel(name: "DRAM0", unit: "mJ", value: 7),
        ])
    }

    /// The choice is written into a copy, so a list the library keeps for itself, or one that cannot be changed, is
    /// left as it is.
    @Test func `a list that cannot be changed is as good as one that can`() throws {
        let functions = try #require(MadeUpLibrary.functions(with: .copyChannels { _, _, _, _, _ in
            MadeUpLibrary.given(NSDictionary(dictionary: MadeUpLibrary.channels))
        }))
        let read = try ReportLibrary.subscribe(to: "Energy Model", where: { $0 == "DRAM0" }, through: functions)
        #expect(read() == [ReportedChannel(name: "DRAM0", unit: "mJ", value: 7)])
    }
}

/// Seven made-up functions in place of the library's. They are plain C functions, as the library's are, so what they
/// give is held and handed over in the same way.
enum MadeUpLibrary {
    /// One of the functions, to put in the place of a good one.
    enum Functions: Sendable {
        case copyChannels(ReportFunctions.CopyChannels)
        case createSubscription(ReportFunctions.CreateSubscription)
        case createSamples(ReportFunctions.CreateSamples)
        case channelGroup(ReportFunctions.ChannelText)
        case channelName(ReportFunctions.ChannelText)
        case channelUnit(ReportFunctions.ChannelText)
        case integerValue(ReportFunctions.IntegerValue)

        /// The name it is looked up by, and where it is.
        var symbol: (name: String, address: UnsafeMutableRawPointer) {
            switch self {
            case let .copyChannels(function):
                ("IOReportCopyChannelsInGroup", unsafeBitCast(function, to: UnsafeMutableRawPointer.self))
            case let .createSubscription(function):
                ("IOReportCreateSubscription", unsafeBitCast(function, to: UnsafeMutableRawPointer.self))
            case let .createSamples(function):
                ("IOReportCreateSamples", unsafeBitCast(function, to: UnsafeMutableRawPointer.self))
            case let .channelGroup(function):
                ("IOReportChannelGetGroup", unsafeBitCast(function, to: UnsafeMutableRawPointer.self))
            case let .channelName(function):
                ("IOReportChannelGetChannelName", unsafeBitCast(function, to: UnsafeMutableRawPointer.self))
            case let .channelUnit(function):
                ("IOReportChannelGetUnitLabel", unsafeBitCast(function, to: UnsafeMutableRawPointer.self))
            case let .integerValue(function):
                ("IOReportSimpleGetIntegerValue", unsafeBitCast(function, to: UnsafeMutableRawPointer.self))
            }
        }
    }

    /// Functions that give what the project expects: a list of three channels, and reports on the ones subscribed to.
    private static let good: [Functions] = [
        .copyChannels { _, _, _, _, _ in given(channels) },
        .createSubscription { _, chosen, answer, _, _ in
            answer.pointee = given(chosen)
            return given(NSObject())
        },
        .createSamples { _, subscribed, _ in given(subscribed) },
        .channelGroup { text("group", of: $0) },
        .channelName { text("name", of: $0) },
        .channelUnit { text("unit", of: $0) },
        .integerValue { _, _ in 7 },
    ]

    /// The seven functions, with one of them changed.
    static func functions(with change: Functions? = nil) -> ReportFunctions? {
        var symbols = Dictionary(uniqueKeysWithValues: good.map(\.symbol))
        if let change {
            symbols[change.symbol.name] = change.symbol.address
        }
        return ReportFunctions { symbols[$0] }
    }

    /// Hands an object over as a function with Create or Copy in its name does: the caller releases it.
    static func given(_ object: AnyObject) -> Unmanaged<CFTypeRef> {
        .passRetained(object)
    }

    /// A list of these channels, where the library keeps them.
    static func list(of channels: AnyObject) -> NSMutableDictionary {
        NSMutableDictionary(object: channels, forKey: NSString("IOReportChannels"))
    }

    /// The channels of the made-up Mac, one of which nothing may read.
    static var channels: NSMutableDictionary {
        list(of: NSArray(array: ["CPU Energy", "GPU Energy", "DRAM0"].map { name in
            NSMutableDictionary(dictionary: ["group": "Energy Model", "name": name, "unit": "mJ"])
        }))
    }

    /// A number where a text belongs. It is kept for good, as what belongs to a channel is by the channel.
    static var number: Unmanaged<CFTypeRef>? {
        .passUnretained(kept)
    }

    private static let kept = NSNumber(value: 42)

    /// A text of a channel, which belongs to the channel.
    private static func text(_ key: String, of channel: CFDictionary) -> Unmanaged<CFTypeRef>? {
        ((channel as NSDictionary).object(forKey: key) as AnyObject?).map { .passUnretained($0) }
    }
}
