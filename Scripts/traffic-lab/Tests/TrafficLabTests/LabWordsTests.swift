// SPDX-License-Identifier: Apache-2.0

import Testing
@testable import TrafficLab

/// What the lab, its stand-ins and its server say to each other, and what each refuses.
struct LabWordsTests {
    private static let request = LabRequest(token: 7, number: 12, hold: 300)!
    private static let target = LabTarget(port: 50000, request: request)

    // MARK: The request

    @Test func `a request is read as it was written`() {
        #expect(Self.request.path == "/7/12/300")
        #expect(LabRequest.read(Self.request.bytes, token: 7) == .request(Self.request))
        let fromCurl = "GET /7/12/300 HTTP/1.1\r\nHost: 127.0.0.1:50000\r\nAccept: */*\r\n\r\n"
        #expect(LabRequest.read(Array(fromCurl.utf8), token: 7) == .request(Self.request))
    }

    @Test func `a request that has not come whole is waited for`() {
        for count in 0 ..< Self.request.bytes.count {
            #expect(LabRequest.read(Array(Self.request.bytes[..<count]), token: 7) == .incomplete)
        }
    }

    @Test(arguments: [
        "GET /8/12/300 HTTP/1.0", "GET /7/12 HTTP/1.0", "GET /7/12/300/1 HTTP/1.0", "GET 7/12/300 HTTP/1.0",
        "GET /7/-1/300 HTTP/1.0", "GET /7/12/60001 HTTP/1.0", "GET /7/+12/300 HTTP/1.0", "GET /7/012/300 HTTP/1.0",
        "GET /7/99999999999999999999/300 HTTP/1.0", "PUT /7/12/300 HTTP/1.0", "GET /7/12/300", "GET / HTTP/1.0", "",
    ])
    func `any other request is refused`(line: String) {
        #expect(LabRequest.read(Array((line + "\r\n\r\n").utf8), token: 7) == .refused)
    }

    @Test func `a request that is too long is refused, whole or not`() {
        let long = [UInt8](repeating: UInt8(ascii: "a"), count: LabRequest.byteLimit)
        #expect(LabRequest.read(long, token: 7) == .refused)
        #expect(LabRequest.read(Self.request.bytes.dropLast(2) + long, token: 7) == .refused)
    }

    // MARK: The orders

    @Test(arguments: [
        .open(target, after: 0), .shell(target, count: 8, after: 600_000), .start(.agentTwo), .quit,
        .tell(0, .tell(63, .open(target, after: 5))), .keepShell, .run(target, after: 480),
    ] as [StandInOrder])
    func `an order is read as it was written`(order: StandInOrder) {
        #expect(StandInOrder(line: order.line) == order)
    }

    @Test func `an order reaches as deep as the lab goes, and no deeper than it may`() {
        let deep = (0 ..< StandInOrder.mostChildren).reduce(StandInOrder.quit) { order, _ in .tell(0, order) }
        #expect(LabStage.depth < StandInOrder.mostChildren)
        #expect(StandInOrder(line: deep.line) == deep)
        #expect(StandInOrder(line: StandInOrder.tell(0, deep).line) == nil)
    }

    @Test(arguments: [
        "", " ", "open", "open 80 7 12 300 0", "open 50000 7 12 300", "open 50000 7 12 300 0 0",
        "open 50000 7 12 300 -1",
        "open 50000 7 12 300 600001", "open 70000 7 12 300 0", "shell 50000 7 12 300 0 0", "shell 50000 7 12 300 65 0",
        "shell 50000 7 999999999 300 2 0", "start sh", "start /bin/sh", "start ../lab-worker", "tell 0", "tell 64 quit",
        "tell 0 rm", "quit now", "Quit", "open  50000 7 12 300 0", "keep-shell now", "run", "run 50000 7 12 300",
        "run 80 7 12 300 0", "run 50000 7 12 300 0 0", "run 50000 7 12 300 600001", "run 50000 7 12 300 0;",
    ])
    func `anything else is no order`(line: String) {
        #expect(StandInOrder(line: line) == nil)
    }

    @Test func `a shell runs curl as its child, once or many times at once`() {
        let command = "/usr/bin/curl -q -s -o /dev/null -m 20 http://127.0.0.1:50000/7/"
        #expect(StandIn.script(Self.target, count: 1) == command + "12/300; :")
        #expect(StandIn.script(Self.target, count: 2) == command + "12/300 & " + command + "13/300 & wait")
    }

    @Test func `only a stand-in's program makes a stand-in`() {
        #expect(StandIn(program: "/tmp/made/lab-worker") != nil)
        #expect(StandIn(program: "/tmp/made/Lab Browser.app/Contents/MacOS/lab-browser") != nil)
        #expect(StandIn(program: "/tmp/made/lab-browser") == nil)
        #expect(StandIn(program: "/tmp/made/traffic-lab") == nil)
    }

    // MARK: The command

    @Test func `the command is read`() {
        #expect(LabCommand(["check"]) == .check)
        #expect(LabCommand(["soak"]) == .soak(minutes: 60))
        #expect(LabCommand(["soak", "--minutes", "5"]) == .soak(minutes: 5))
        #expect(LabCommand(["stand-in"]) == .standIn)
        for refused in [[], ["Check"], ["check", "now"], ["soak", "--minutes"], ["soak", "--minutes", "0"]] {
            #expect(LabCommand(refused) == nil)
        }
    }

    // MARK: The plan

    /// Of a hundred lasting connections of one kind, each tenth of the time between two looks has ten begin in it, and
    /// each half of the plan has fifty.
    @Test func `the lasting connections begin evenly between two looks`() {
        for (interval, length) in [(Duration.seconds(1), Duration.seconds(60)), (.seconds(5), .seconds(150))] {
            let moments = LabPlan.spread(100, over: length, interval, from: 0.37)
            var tenths = [Int](repeating: 0, count: 10)
            for moment in moments {
                tenths[Int((moment / interval).truncatingRemainder(dividingBy: 1) * 10)] += 1
            }
            #expect(tenths.allSatisfy { 9 ... 11 ~= $0 })
            #expect(moments.allSatisfy { .zero ... length ~= $0 })
            #expect(48 ... 52 ~= moments.count { $0 < length / 2 })
        }
    }

    @Test func `every connection of a plan has a number of its own, and the drill goes on from there`() {
        for check in LabCheck.all {
            let plan = LabPlan(interval: check.interval, length: check.length, size: check.size)
            let orders = plan.orders + LabCheck.drill(after: plan)
            let numbers = orders.flatMap(\.connections).map(\.number)
            #expect(Set(numbers).count == numbers.count)
            #expect(plan.orders.map(\.due) == plan.orders.map(\.due).sorted())
            let watched = plan.orders.filter { $0.owner.isWatched && $0.maker == .child(atOnce: 1) }
            #expect(Dictionary(grouping: watched, by: \.hold).mapValues(\.count) == [20: 30, 100: 30, 300: 30])
            #expect(Set(watched.map(\.owner)) == Set(LabOwner.watched))
        }
    }

    @Test func `a second of the soak starts as many processes as it is to`() {
        var next = 1
        let soak = LabSoak()
        let orders = (0 ..< 60).flatMap { soak.orders(ofSecond: $0, next: &next) }
        let shells = orders.filter { $0.maker == .child(atOnce: 1) }
        #expect(shells.count * 2 == 60 * soak.startsPerSecond)
        #expect(Set(orders.map(\.first)).count == orders.count)
        #expect(orders.allSatisfy { $0.owner != .outlived && $0.first < next })
        #expect(Set(shells.map(\.owner)) == [.first, .beside, .inside, .deep, .program])
    }
}
