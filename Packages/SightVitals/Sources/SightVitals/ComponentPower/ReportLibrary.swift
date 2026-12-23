// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// UNDOCUMENTED INTERFACE, allowed by docs/decisions.md #42 D for the power of components and nothing else.
//
// libIOReport is a private library of macOS. The SDK lists the names of its functions in a stub and has no header for
// it, and Apple documents none of it. What each function takes and gives was worked out by calling it
// (docs/engineering/spikes/S2-sensors.md §10). A macOS release can change or remove any of it, so the seven functions
// used are looked up by name when first needed, and one that is missing leaves the app without these figures and
// nothing worse.
//
// The library reports on much more than power, and some of its other groups name devices nearby. So one group is
// listed, every channel is asked whether it is of that group, and one the caller does not want is asked for its name
// and nothing else. None of the seven functions changes anything.
//
// This is the only file that may name any of them. Scripts/check-imports.swift holds the package to that, and
// `PinnedCodeTests` compares the code of this file with a copy, so no change to it goes by unseen.

/// One channel of a report, as it was when the report was made. Its texts are untrusted.
struct ReportedChannel: Sendable, Equatable {
    let name: String
    /// What its value counts in, as the library writes it, or `nil` when it does not say.
    let unit: String?
    let value: Int64
}

/// Subscribes to the counters macOS reports on and reads them.
///
/// It makes the calls and nothing else. It names no group and no channel: the caller does, so a test that stands in
/// for it sees everything a source asks for.
enum ReportLibrary {
    /// Whether the caller wants the channel of this name.
    typealias Choice = @Sendable (_ channelName: String) -> Bool

    /// Subscribes to those channels of a group that are wanted, or says why not.
    typealias Opener = @Sendable (_ group: String, _ isWanted: @escaping Choice) throws(ReportFailure) -> Reader

    /// Reads every channel subscribed to as it is now, or gives `nil` when the system makes no report. The
    /// subscription ends when the last copy of this has gone.
    typealias Reader = @Sendable () -> [ReportedChannel]?

    /// Subscribes to the channels of this Mac.
    static func subscribe(to group: String, where isWanted: @escaping Choice) throws(ReportFailure) -> Reader {
        guard let functions else { throw .noLibrary }
        return try subscribe(to: group, where: isWanted, through: functions)
    }

    /// Subscribes through these functions: this Mac's, or in a test made-up ones.
    static func subscribe(
        to group: String, where isWanted: @escaping Choice, through functions: ReportFunctions
    ) throws(ReportFailure) -> Reader {
        let given = functions.copyChannels(group as CFString, nil, 0, 0, 0)?.takeRetainedValue()
        guard let listed = given as? NSDictionary else { throw .noChannels }
        let wanted = functions.channels(in: listed).filter { channel in
            functions.name(of: channel, in: group).map(isWanted) ?? false
        }
        guard !wanted.isEmpty else { throw .noChannels }
        // A copy takes the choice, since the library's own list may be one that cannot be changed.
        let chosen = NSMutableDictionary(dictionary: listed)
        chosen[ReportFunctions.channelsKey] = wanted
        var answer: Unmanaged<CFTypeRef>?
        let subscription = functions.createSubscription(nil, chosen, &answer, 0, nil)?.takeRetainedValue()
        let subscribed = answer?.takeRetainedValue() as? NSDictionary
        guard let subscription, let subscribed else { throw .refused }
        let handle = Handle(functions: functions, subscription: subscription, channels: subscribed)
        return { handle.read(group, isWanted) }
    }

    /// The functions of this Mac's library, looked up once. They are part of the system the app started on, so one that
    /// is missing does not turn up later.
    private static let functions: ReportFunctions? = {
        guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        return ReportFunctions { dlsym(library, $0) }
    }()

    /// Holds a subscription for as long as it can be read.
    ///
    /// Unchecked because the system's objects are not marked `Sendable`. All are set once. The functions are called on
    /// them by one thread at a time, since a source makes every call on its one `OffPoolReader`; anywhere else they are
    /// only kept and released, which Core Foundation allows on any thread.
    private final class Handle: @unchecked Sendable {
        private let functions: ReportFunctions
        private let subscription: CFTypeRef
        private let channels: CFDictionary

        init(functions: ReportFunctions, subscription: CFTypeRef, channels: CFDictionary) {
            self.functions = functions
            self.subscription = subscription
            self.channels = channels
        }

        func read(_ group: String, _ isWanted: Choice) -> [ReportedChannel]? {
            let given = functions.createSamples(subscription, channels, nil)?.takeRetainedValue()
            guard let report = given as? NSDictionary else { return nil }
            return functions.channels(in: report).compactMap { channel in
                guard let name = functions.name(of: channel, in: group), isWanted(name) else { return nil }
                return ReportedChannel(
                    name: name,
                    unit: functions.channelUnit(channel)?.takeUnretainedValue() as? String,
                    value: functions.integerValue(channel, 0)
                )
            }
        }
    }
}

/// The seven functions. Those with Create or Copy in their names give an object the caller owns, so what they return
/// is taken retained and released by Swift. Those with Get give one that belongs to the channel.
///
/// Every object is declared as one of a type that is not known, and is asked what it is before it is used: a macOS
/// release that gives something else leaves the app without these figures, and does not end it.
struct ReportFunctions: Sendable {
    typealias CopyChannels = @convention(c) @Sendable (CFString, CFString?, UInt64, UInt64, UInt64)
        -> Unmanaged<CFTypeRef>?
    typealias CreateSubscription = @convention(c) @Sendable (
        CFAllocator?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>, UInt64, CFTypeRef?
    ) -> Unmanaged<CFTypeRef>?
    typealias CreateSamples = @convention(c) @Sendable (CFTypeRef, CFDictionary, CFTypeRef?)
        -> Unmanaged<CFTypeRef>?
    typealias ChannelText = @convention(c) @Sendable (CFDictionary) -> Unmanaged<CFTypeRef>?
    /// The second argument is not known. Spike S2 gave zero.
    typealias IntegerValue = @convention(c) @Sendable (CFDictionary, Int32) -> Int64

    /// Where a list or a report holds its channels. It is how the library writes one, and asks for nothing.
    static let channelsKey = "IOReportChannels"

    let copyChannels: CopyChannels
    let createSubscription: CreateSubscription
    let createSamples: CreateSamples
    let channelGroup: ChannelText
    let channelName: ChannelText
    let channelUnit: ChannelText
    let integerValue: IntegerValue

    /// Looks every function up by its name, or gives `nil` when one is missing.
    init?(symbol: (String) -> UnsafeMutableRawPointer?) {
        guard let copyChannels = symbol("IOReportCopyChannelsInGroup"),
              let createSubscription = symbol("IOReportCreateSubscription"),
              let createSamples = symbol("IOReportCreateSamples"),
              let channelGroup = symbol("IOReportChannelGetGroup"),
              let channelName = symbol("IOReportChannelGetChannelName"),
              let channelUnit = symbol("IOReportChannelGetUnitLabel"),
              let integerValue = symbol("IOReportSimpleGetIntegerValue")
        else { return nil }
        self.copyChannels = unsafeBitCast(copyChannels, to: CopyChannels.self)
        self.createSubscription = unsafeBitCast(createSubscription, to: CreateSubscription.self)
        self.createSamples = unsafeBitCast(createSamples, to: CreateSamples.self)
        self.channelGroup = unsafeBitCast(channelGroup, to: ChannelText.self)
        self.channelName = unsafeBitCast(channelName, to: ChannelText.self)
        self.channelUnit = unsafeBitCast(channelUnit, to: ChannelText.self)
        self.integerValue = unsafeBitCast(integerValue, to: IntegerValue.self)
    }

    /// The channels in a list or a report, or none when it does not hold them as expected.
    func channels(in list: NSDictionary) -> [NSDictionary] {
        list[Self.channelsKey] as? [NSDictionary] ?? []
    }

    /// The name of a channel, or `nil` when it is not of this group. Then it is not asked for its name.
    func name(of channel: NSDictionary, in group: String) -> String? {
        guard channelGroup(channel)?.takeUnretainedValue() as? String == group else { return nil }
        return channelName(channel)?.takeUnretainedValue() as? String
    }
}
