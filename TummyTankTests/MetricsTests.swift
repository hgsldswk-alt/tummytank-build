import Foundation
import XCTest
@testable import TummyTank

final class MetricsTests: XCTestCase {
    private let utc = Day.calendar(mondayFirst: true, zone: TimeZone(secondsFromGMT: 0)!)
    private let owner = TankData.ownerID

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12,
                      in calendar: Calendar? = nil) -> Date {
        (calendar ?? utc).date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func visit(_ time: Date, _ type: Int = 4) -> Entry {
        Entry(profileID: owner, date: time, type: type, detailsConfirmed: true)
    }

    private func metrics(_ entries: [Entry], at now: Date, pro: Bool = true) -> TankMetrics {
        TankMetrics.evaluate(entries, now: now, calendar: utc, pro: pro)
    }

    func testWaterUsesCivilMidnightsAndAnEmptyTankStaysClear() {
        let last = date(2026, 12, 31, 23)
        XCTAssertEqual(TankMetrics.water(last: nil, now: last, calendar: utc), .clear)
        let expected: [Clarity] = [.clear, .hazy, .hazy, .murky, .murky]
        for index in expected.indices {
            let now = date(2027, 1, index + 1, 0)
            let result = metrics([visit(last)], at: now)
            XCTAssertEqual(result.clarity, expected[index])
            XCTAssertEqual(result.streak, index == 0 ? 1 : 0)
            XCTAssertEqual(result.today, 0)
        }
    }

    func testBackfillRebuildsRunsAndDeletionRevertsDiscoveries() {
        let now = date(2024, 3, 5)
        let feb = visit(date(2024, 2, 28))
        let leap = visit(date(2024, 2, 29))
        let march = (1...5).map { visit(date(2024, 3, $0)) }
        var entries = march + [feb]
        let initial = metrics(entries, at: now)
        XCTAssertEqual(initial.streak, 5)
        XCTAssertFalse(initial.unlocked.contains(20))
        entries.append(leap)
        let restored = metrics(entries, at: now)
        XCTAssertEqual(restored.streak, 7)
        XCTAssertEqual(restored.species.last, 20)
        XCTAssertTrue(restored.unlocked.contains(20))
        entries.removeAll { $0.id == leap.id }
        XCTAssertEqual(metrics(entries, at: now), initial)
        entries.removeAll()
        let empty = metrics(entries, at: now)
        XCTAssertNil(empty.last)
        XCTAssertTrue(empty.species.isEmpty)
        XCTAssertEqual(empty.streak, 0)
        XCTAssertTrue(empty.unlocked.isEmpty)
    }

    func testSameDayNeverOverwritesAndOnlyLastThirtyAreVisible() {
        let now = date(2026, 4, 9)
        let visits = (1...60).map { visit(now.addingTimeInterval(Double(-$0))) }
        let full = metrics(visits + [visit(now.addingTimeInterval(1))], at: now)
        XCTAssertEqual(full.today, 60)
        XCTAssertEqual(full.streak, 1)
        XCTAssertEqual(full.creatures.count, 60)
        XCTAssertEqual(full.species.count, 30)
        XCTAssertEqual(full.species, visits.prefix(30).reversed().compactMap { full.creatures[$0.id] })
        XCTAssertEqual(full.unlocked, Set(0..<20))
        XCTAssertEqual(metrics(visits, at: now, pro: false).unlocked, Set(0..<8))
        let duplicateTime = metrics([visit(now), visit(now)], at: now)
        XCTAssertEqual(duplicateTime.today, 2)
        XCTAssertEqual(duplicateTime.creatures.count, 2)
    }

    func testAllKindsReachableWithRareAndSeasonalFirstVisits() {
        let start = date(2026, 12, 12)
        let visits = (0..<21).map { visit(utc.date(byAdding: .day, value: $0, to: start)!) }
        let season = metrics(visits, at: date(2027, 1, 1))
        XCTAssertEqual(season.streak, 21)
        XCTAssertEqual(season.species[6], 20)
        XCTAssertEqual(season.species[13], 23)
        XCTAssertEqual(season.species.last, 22)
        let ordinary = date(2027, 3, 14)
        let twoWeeks = (1...14).map { visit(date(2027, 3, $0)) }
        let rare = metrics(twoWeeks, at: ordinary)
        XCTAssertEqual(rare.species.last, 21)
        let repeated = (0..<20).map { _ in visit(ordinary) }
        let all = metrics(visits + twoWeeks + repeated, at: ordinary)
        XCTAssertEqual(all.unlocked, Set(0..<24))
        XCTAssertEqual(all.species.count, 30)
        XCTAssertEqual(metrics(visits + twoWeeks + repeated, at: ordinary, pro: false).unlocked,
                       Set(0..<8))
        let alternatives = (1...7).compactMap { metrics([visit(ordinary, $0)], at: ordinary).species.first }
        XCTAssertEqual(Set(alternatives).count, 7)
    }

    func testStatsIncludeBoundaryDaysAndIntervalsOnlyBetweenActiveDays() {
        let entries = [
            visit(date(2026, 12, 29)),
            Entry(profileID: owner, date: date(2026, 12, 30, 0), type: 1, pain: 2, medicine: true,
                  detailsConfirmed: true),
            visit(date(2026, 12, 30, 23), 7),
            visit(date(2027, 1, 1, 23)),
            visit(date(2027, 1, 2, 23)),
            visit(date(2027, 1, 3, 0))
        ]
        let start = date(2026, 12, 30)
        let end = date(2027, 1, 2)
        let result = TankStats.evaluate(entries, days: [], from: start, through: end,
                                        calendar: utc, now: date(2027, 1, 3))
        XCTAssertEqual(result.total, 4)
        XCTAssertEqual(result.dates.first, utc.startOfDay(for: start))
        XCTAssertEqual(result.dates.last, utc.startOfDay(for: end))
        XCTAssertEqual(result.counts, [2, 0, 1, 1])
        XCTAssertEqual(result.intervals, [2, 1])
        XCTAssertEqual(result.meanInterval, 1.5)
        XCTAssertEqual(result.types, [1, 0, 0, 2, 0, 0, 1])
        XCTAssertEqual(result.hours[0], 1)
        XCTAssertEqual(result.hours[23], 3)
        XCTAssertEqual(result.painCount, 1)
        XCTAssertEqual(result.medicineCount, 1)
        let empty = TankStats.evaluate(entries, days: [], from: end, through: start, calendar: utc, now: end)
        XCTAssertEqual(empty.total, 0)
        XCTAssertTrue(empty.dates.isEmpty)
        XCTAssertNil(empty.meanInterval)
    }

    func testFoodComparisonPairsKnownDaysOnlyWithTheirFollowingDay() throws {
        let days = [
            DayRecord(profileID: owner, day: CivilDay(date(2026, 12, 30), utc), foods: ["veg", "coffee"]),
            DayRecord(profileID: owner, day: CivilDay(date(2026, 12, 31), utc), foods: ["coffee"]),
            DayRecord(profileID: owner, day: CivilDay(date(2027, 1, 1), utc), foods: ["veg"]),
            DayRecord(profileID: owner, day: CivilDay(date(2027, 1, 2), utc), water: 8),
            DayRecord(profileID: owner, day: CivilDay(date(2027, 1, 3), utc), foods: ["spicy"])
        ]
        let entries = [visit(date(2026, 12, 31)), visit(date(2027, 1, 1, 0)),
                       visit(date(2027, 1, 1, 22)), visit(date(2027, 1, 3))]
        let result = TankStats.evaluate(entries, days: days, from: date(2026, 12, 30),
                                        through: date(2027, 1, 3), calendar: utc, now: date(2027, 1, 3))
        XCTAssertEqual(result.foods.map(\.tag), ["coffee", "veg"])
        let veg = try XCTUnwrap(result.foods.first { $0.tag == "veg" })
        XCTAssertEqual(veg.withDays, 2)
        XCTAssertEqual(veg.withCount, 1)
        XCTAssertEqual(veg.withoutDays, 1)
        XCTAssertEqual(veg.withoutCount, 2)
        XCTAssertEqual(result.foods.first?.withCount, 3)
    }

    func testTimeZoneChangesDayBucketsWithoutChangingTheInstants() throws {
        let tokyo = Day.calendar(mondayFirst: true, zone: try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo")))
        let entries = [visit(date(2026, 12, 31, 14)), visit(date(2026, 12, 31, 16))]
        let now = date(2026, 12, 31, 17)
        let local = TankMetrics.evaluate(entries, now: now, calendar: tokyo, pro: true)
        XCTAssertEqual(local.streak, 2)
        XCTAssertEqual(local.today, 1)
        XCTAssertEqual(local.species.last, 22)
        XCTAssertEqual(metrics(entries, at: now).today, 2)
        let localStats = TankStats.evaluate(entries, days: [], from: entries[0].date, through: now,
                                            calendar: tokyo, now: now)
        XCTAssertEqual(localStats.counts, [1, 1])
        XCTAssertEqual(localStats.hours[23], 1)
        XCTAssertEqual(localStats.hours[1], 1)
        let selected = CivilDay(date(2026, 12, 31, 0), utc)
        let data = TankData(logs: entries, days: [DayRecord(profileID: owner, day: selected)])
        XCTAssertEqual(data.logs, entries)
        XCTAssertEqual(data.days[0].day.date(in: tokyo), date(2026, 12, 31, 0, in: tokyo))
    }

    func testDaylightSavingUsesCalendarDaysInsteadOfSeconds() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let cal = Day.calendar(mondayFirst: false, zone: zone)
        let first = date(2026, 3, 7, 0, in: cal)
        let last = date(2026, 3, 9, 0, in: cal)
        XCTAssertEqual(last.timeIntervalSince(first), 47 * 3600)
        let stats = TankStats.evaluate([visit(first), visit(last)], days: [],
                                       from: first, through: last, calendar: cal, now: last)
        XCTAssertEqual(stats.counts, [1, 0, 1])
        XCTAssertEqual(stats.intervals, [2])
        XCTAssertEqual(TankMetrics.water(last: first, now: last, calendar: cal), .hazy)
        XCTAssertEqual(cal.firstWeekday, 1)
        XCTAssertEqual(utc.firstWeekday, 2)
    }

    func testMidnightDaylightSavingDoesNotBreakAStreak() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Santiago"))
        let cal = Day.calendar(mondayFirst: true, zone: zone)
        let first = date(2026, 9, 6, in: cal)
        let last = date(2026, 9, 7, in: cal)
        let visits = [visit(first), visit(last)]
        let firstDay = CivilDay(first, cal)
        XCTAssertEqual(firstDay.date(in: cal), cal.startOfDay(for: first))
        XCTAssertEqual(firstDay.adding(days: 1), CivilDay(last, cal))
        XCTAssertEqual(Day.distance(first, last, cal), 1)
        XCTAssertEqual(Day.distance(last, first, cal), -1)
        XCTAssertEqual(TankMetrics.evaluate(visits, now: last, calendar: cal, pro: true).streak, 2)
        let stats = TankStats.evaluate(visits, days: [], from: first, through: last, calendar: cal, now: last)
        XCTAssertEqual(stats.counts, [1, 1])
        XCTAssertEqual(stats.intervals, [1])
        XCTAssertEqual(stats.meanInterval, 1)
    }

    func testUnconfirmedQuickLogsCountWithoutInventingDetailsAndFutureTimesAreExcluded() throws {
        let now = date(2026, 12, 28, 10)
        var data = TankData()
        try data.recordFromWidget(profileID: owner, small: true, pro: false, now: now)
        data.logs.append(Entry(profileID: owner, date: now, type: 7, pain: 8, medicine: true,
                               detailsConfirmed: true))
        data.logs.append(visit(date(2026, 12, 28, 11)))
        XCTAssertFalse(data.logs[0].detailsConfirmed)
        let stats = TankStats.evaluate(data.logs, days: [], from: now, through: now, calendar: utc, now: now)
        XCTAssertEqual(metrics(data.logs, at: now).today, 2)
        XCTAssertEqual(stats.total, 2)
        XCTAssertEqual(stats.counts, [2])
        XCTAssertEqual(stats.hours[10], 2)
        XCTAssertEqual(stats.hours[11], 0)
        XCTAssertEqual(stats.types, [0, 0, 0, 0, 0, 0, 1])
        XCTAssertEqual(stats.unconfirmedCount, 1)
        XCTAssertEqual(stats.painCount, 1)
        XCTAssertEqual(stats.medicineCount, 1)
        XCTAssertEqual(data.logs.count, 3)
    }
}
