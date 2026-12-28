import Foundation
import XCTest
@testable import TummyTank

final class DailyTests: XCTestCase {
    private let owner = TankData.ownerID
    private let target = CivilDay(year: 2026, month: 12, day: 28)

    private func repository() -> TankRepository {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
                                                                                   isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return TankRepository(root: folder)
    }

    func testEmptyAndEditedShanghaiDraftsNeverOverwriteThePreviousUTCDay() throws {
        let shanghai = Day.calendar(mondayFirst: true, zone: try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai")))
        let utc = Day.calendar(mondayFirst: true, zone: try XCTUnwrap(TimeZone(secondsFromGMT: 0)))
        let openedAt = target.date(in: shanghai)
        let selected = CivilDay(openedAt, shanghai)
        let previous = DayRecord(profileID: owner, day: target.adding(days: -1), water: 7)
        XCTAssertEqual(CivilDay(openedAt, utc), previous.day)
        XCTAssertEqual(CivilDay(selected.date(in: utc), utc), target)
        let repo = repository()
        try repo.update { $0.days = [previous] }
        let empty = DailyDraft(profileID: owner, day: selected, data: try repo.read())
        try repo.update { try empty.commit(into: &$0, pro: false) }
        XCTAssertEqual(try repo.read().days, [previous])
        let filled = DailyDraft(profileID: owner, day: selected, data: try repo.read())
        filled.draft.water = 4
        try repo.update { try filled.commit(into: &$0, pro: false) }
        let after = try repo.read()
        XCTAssertEqual(after.days, [previous, filled.draft])
        XCTAssertEqual(after.days[1].day.key, "2026-12-28")
        let clear = DailyDraft(profileID: owner, day: target, data: after)
        clear.draft.water = 0
        try repo.update { try clear.commit(into: &$0, pro: false) }
        XCTAssertEqual(try repo.read().days, [previous])
    }

    func testDailyTargetInsertedReplacedOrEditedSinceOpeningAbortsTheWholeWrite() throws {
        let repo = repository()
        let missing = DailyDraft(profileID: owner, day: target, data: try repo.read())
        let original = DayRecord(profileID: owner, day: target, water: 2)
        try repo.update { $0.days = [original] }
        XCTAssertThrowsError(try repo.update { try missing.commit(into: &$0, pro: true) })
        let session = DailyDraft(profileID: owner, day: target, data: try repo.read())
        session.custom.append("tag:rice")
        session.draft.water = 0
        try repo.update { $0.days[0].id = UUID() }
        let replaced = try repo.read()
        XCTAssertThrowsError(try repo.update { try session.commit(into: &$0, pro: true) })
        XCTAssertEqual(try repo.read(), replaced)
        let next = DailyDraft(profileID: owner, day: target, data: replaced)
        try repo.update { $0.days[0].water += 1 }
        XCTAssertThrowsError(try repo.update { try next.commit(into: &$0, pro: true) })
        XCTAssertEqual(try repo.read().days[0].water, 3)
    }

    func testLostAccessKeepsDraftAndTagsBelongOnlyToTheOriginalProfile() throws {
        let child = Profile(name: "A")
        var data = TankData()
        data.profiles.append(child)
        data.selectedID = child.id
        data.customFoods[owner] = ["tag:tea"]
        let session = DailyDraft(profileID: child.id, day: target, data: data)
        XCTAssertTrue(session.custom.isEmpty)
        session.custom = ["tag:rice"]
        session.draft.foods = session.custom
        let before = data
        XCTAssertThrowsError(try session.commit(into: &data, pro: false))
        XCTAssertEqual(data, before)
        data.selectedID = owner
        XCTAssertThrowsError(try session.commit(into: &data, pro: true))
        XCTAssertTrue(data.days.isEmpty)
        data.selectedID = child.id
        try session.commit(into: &data, pro: true)
        XCTAssertEqual(data.days, [session.draft])
        XCTAssertEqual(data.customFoods[child.id], ["tag:rice"])
        XCTAssertEqual(DailyDraft(profileID: owner, day: target, data: data).custom, ["tag:tea"])
    }

    func testCivilDatesRejectInvalidCalendarComponentsBeforeSaving() {
        XCTAssertTrue(CivilDay(year: 2024, month: 2, day: 29).isValid)
        XCTAssertFalse(CivilDay(year: 2026, month: 2, day: 29).isValid)
        XCTAssertFalse(CivilDay(year: 2026, month: Int.max, day: 1).isValid)
        let invalid = DayRecord(profileID: owner, day: CivilDay(year: 2026, month: 4, day: 31))
        XCTAssertThrowsError(try TankData(days: [invalid]).validate())
    }
}
