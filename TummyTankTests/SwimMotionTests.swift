import Foundation
import XCTest
@testable import TummyTank

final class SwimMotionTests: XCTestCase {
    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: seconds)
    }

    private func input(_ members: [TankMember], arrival: UUID? = nil, clarity: Clarity = .clear,
                       still: Bool = false, reduced: Bool = false) -> TankMotion.Input {
        TankMotion.Input(routes: SwimRoute.layout(members), clarity: clarity, arrival: arrival,
                         still: still, reduced: reduced)
    }

    func testSecondArrivalKeepsTheFirstFishInMotionEvenForIdenticalSpecies() throws {
        let first = TankMember(recordID: UUID(), species: 0)
        let second = TankMember(recordID: UUID(), species: 0)
        let previous = TankMotion(input([first]), after: nil, at: date(-0.25))
        let original = try XCTUnwrap(previous.input.routes.first)
        let before = previous.frame(at: date(0)).pose(for: original)
        XCTAssertNotEqual(before, original.cruising(at: 0))

        let pair = input([first, second], arrival: second.recordID)
        let motion = TankMotion(pair, after: previous, at: date(0))
        let resident = try XCTUnwrap(pair.routes.first { $0.member == first })
        let newcomer = try XCTUnwrap(pair.routes.first { $0.member == second })
        let start = motion.frame(at: date(0))
        XCTAssertEqual(start.pose(for: resident), before)
        XCTAssertEqual(before.length, 344)
        XCTAssertEqual(start.pose(for: newcomer).y, -144)

        let mid = motion.frame(at: date(0.58))
        let turning = mid.pose(for: resident)
        let target = resident.cruising(at: mid.time)
        XCTAssertEqual(turning.length, 281, accuracy: 0.001)
        XCTAssertEqual(turning.x, (before.x + target.x) / 2, accuracy: 0.001)
        XCTAssertLessThan(turning.y, (before.y + target.y) / 2)
        XCTAssertGreaterThan(abs(turning.facing), 0)
        XCTAssertLessThan(abs(turning.facing), abs(before.facing))
        let end = motion.frame(at: date(1.16))
        XCTAssertEqual(end.pose(for: resident), resident.cruising(at: end.time))
        XCTAssertEqual(end.pose(for: resident).length, 218)
        XCTAssertLessThan(end.pose(for: resident).facing * before.facing, 0)

        let cruising = TankMotion(input([first, second]), after: motion, at: date(1.16))
        let resumed = cruising.frame(at: date(1.16))
        XCTAssertNil(resumed.joined)
        for route in pair.routes {
            XCTAssertEqual(resumed.pose(for: route), end.pose(for: route))
        }
    }

    func testOnlyRequestedIDEntersEvenWhenForegroundSlotsSwap() throws {
        let goldfish = TankMember(recordID: UUID(), species: 8)
        let latest = TankMember(recordID: UUID(), species: 3)
        let added = TankMember(recordID: UUID(), species: 1)
        let previous = TankMotion(input([goldfish, latest]), after: nil, at: date(-4))
        let school = input([goldfish, added, latest], arrival: added.recordID)
        let motion = TankMotion(school, after: previous, at: date(0))
        let start = motion.frame(at: date(0))
        XCTAssertEqual(school.routes.map(\.member), [added, goldfish, latest])
        for route in school.routes {
            if route.member == added {
                XCTAssertEqual(start.pose(for: route).y, -144)
            } else {
                let old = try XCTUnwrap(previous.input.routes.first { $0.member == route.member })
                XCTAssertEqual(start.pose(for: route), old.cruising(at: 4))
            }
        }
    }

    func testDropLoopAndJoinSignalShareTheSameClockInStillDemo() throws {
        let fish = TankMember(recordID: UUID(), species: 3)
        let demo = input([fish], arrival: fish.recordID, still: true)
        let motion = TankMotion(demo, after: nil, at: date(0))
        let route = try XCTUnwrap(demo.routes.first)
        func pose(_ seconds: TimeInterval) -> SwimPose {
            motion.frame(at: date(seconds)).pose(for: route)
        }
        XCTAssertFalse(demo.frozen)
        XCTAssertEqual(pose(0.125).y, 61, accuracy: 0.001)
        XCTAssertEqual(pose(0.25).y, 266, accuracy: 0.001)
        XCTAssertGreaterThan(pose(0.4).x, 672)
        XCTAssertEqual(pose(0.52).y, 444, accuracy: 0.001)
        XCTAssertLessThan(pose(0.65).x, 672)
        XCTAssertEqual(pose(0.79).y, 266, accuracy: 0.001)
        XCTAssertEqual(pose(0.975).length, 316, accuracy: 0.001)
        XCTAssertNil(motion.frame(at: date(0.82)).joined)
        XCTAssertNil(motion.frame(at: date(1.159)).joined)
        XCTAssertEqual(motion.frame(at: date(1.16)).joined, fish.recordID)
        XCTAssertEqual(pose(1.16), route.cruising(at: 0))

        let resting = TankMotion(input([fish], still: true), after: motion, at: date(1.2))
        XCTAssertEqual(resting.frame(at: date(3)).pose(for: route), pose(1.16))
        XCTAssertNil(resting.frame(at: date(3)).joined)
    }

    func testReduceMotionSettlesImmediatelyEvenDuringAnArrival() throws {
        let fish = TankMember(recordID: UUID(), species: 2)
        let old = TankMotion(input([], clarity: .murky), after: nil, at: date(-1))
        let entry = TankMotion(input([fish], arrival: fish.recordID), after: old, at: date(0))
        let mid = entry.frame(at: date(0.5))
        XCTAssertEqual(mid.mist, 0.5, accuracy: 0.001)
        XCTAssertNotNil(mid.rippleAge)
        let reduced = input([fish], arrival: fish.recordID, reduced: true)
        let route = try XCTUnwrap(reduced.routes.first)
        XCTAssertTrue(reduced.frozen)
        for previous in [old, entry] {
            let settled = TankMotion(reduced, after: previous, at: date(0.5))
            let frame = settled.frame(at: date(0.5))
            XCTAssertTrue(frame.still)
            XCTAssertEqual(frame.joined, fish.recordID)
            XCTAssertNil(frame.rippleAge)
            XCTAssertEqual(frame.mist, 0)
            XCTAssertEqual(frame.pose(for: route), route.cruising(at: 0))
            XCTAssertEqual(settled.frame(at: date(10)).pose(for: route), frame.pose(for: route))
        }
    }

    func testInterruptedRegroupUsesCurrentPosesIncludingTheLoopingFish() throws {
        let a = TankMember(recordID: UUID(), species: 9)
        let b = TankMember(recordID: UUID(), species: 8)
        let c = TankMember(recordID: UUID(), species: 1)
        let one = TankMotion(input([a]), after: nil, at: date(-5))
        let two = TankMotion(input([a, b], arrival: b.recordID), after: one, at: date(0))
        let now = date(0.42)
        let three = TankMotion(input([a, b, c], arrival: c.recordID), after: two, at: now)
        for old in two.input.routes {
            let new = try XCTUnwrap(three.input.routes.first { $0.member == old.member })
            XCTAssertEqual(three.frame(at: now).pose(for: new), two.frame(at: now).pose(for: old))
        }
        XCTAssertEqual(three.frame(at: date(2)).joined, c.recordID)
    }

    func testWaterChangeDoesNotReplayTheSameArrival() throws {
        let fish = TankMember(recordID: UUID(), species: 4)
        let old = TankMotion(input([fish], arrival: fish.recordID), after: nil, at: date(0))
        let now = date(0.6)
        let next = input([fish], arrival: fish.recordID, clarity: .hazy)
        let changed = TankMotion(next, after: old, at: now)
        let frame = changed.frame(at: now)
        let route = try XCTUnwrap(next.routes.first)
        XCTAssertEqual(frame.pose(for: route), old.frame(at: now).pose(for: route))
        XCTAssertEqual(frame.rippleAge, old.frame(at: now).rippleAge)
        XCTAssertEqual(changed.frame(at: date(1.16)).joined, fish.recordID)
    }

    func testMetricsKeepRecordIDsThroughTimestampTiesAndThirtyFishLimit() {
        let now = date(0)
        let entries = (0..<31).map { _ in Entry(profileID: TankData.ownerID, date: now) }
        let metrics = TankMetrics.evaluate(entries, now: now, calendar: Day.calendar(mondayFirst: true), pro: false)
        XCTAssertEqual(metrics.members.compactMap(\.recordID), Array(entries.suffix(30)).map(\.id))
        for member in metrics.members {
            XCTAssertEqual(member.recordID.flatMap { metrics.creatures[$0] }, member.species)
        }
        let ids = SwimRoute.layout(metrics.members).compactMap { $0.member.recordID }
        XCTAssertEqual(ids.last, entries.last?.id)
        XCTAssertEqual(Set(ids), Set(entries.dropFirst().map(\.id)))
    }
}
