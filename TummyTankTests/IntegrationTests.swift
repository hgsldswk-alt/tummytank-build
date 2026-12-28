import Foundation
import XCTest
@testable import TummyTank

final class IntegrationTests: XCTestCase {
    func testWidgetWritesOncePerTapAndRejectsStaleProfiles() throws {
        var data = TankData()
        let owner = data.selectedID
        let other = Profile(name: "Family")
        data.profiles.append(other)
        data.settings.locked = true
        for _ in 0..<3 {
            try data.recordFromWidget(profileID: owner, small: true, pro: false, now: Demo.date)
        }
        XCTAssertEqual(Set(data.logs.map(\.id)).count, 3)
        XCTAssertTrue(data.logs.allSatisfy { $0.type == 4 && $0.date == Demo.date && !$0.detailsConfirmed })
        XCTAssertThrowsError(try data.recordFromWidget(profileID: owner, small: false, pro: false, now: Demo.date))
        data.selectedID = other.id
        XCTAssertThrowsError(try data.recordFromWidget(profileID: owner, small: true, pro: true, now: Demo.date))
        try data.recordFromWidget(profileID: other.id, small: false, pro: true, now: Demo.date)
        XCTAssertEqual(data.entries(for: owner).count, 3)
        XCTAssertEqual(data.entries(for: other.id).count, 1)
        try data.validate()
    }

    func testCSVQuotesMultilingualTextAndEscapesSpreadsheetFormulas() {
        let owner = TankData.ownerID
        let notes = ["中文,\"English\"\n日本語", "=1+2", "+8", "-3", "  @SUM(A1)", "\t=H1"]
        let entries = notes.map { Entry(profileID: owner, date: Demo.date, note: $0, detailsConfirmed: true) }
        let day = DayRecord(profileID: owner, day: CivilDay(Demo.date, TankData().calendar), water: 14,
                            foods: ["tag:=1+1", "tag:豆腐", "tag:coffee"], exercise: 42, sleep: 7.5)
        let bytes = csvData(entries, days: [day], profileCode: TankData().profileCode(for: owner))
        XCTAssertTrue(bytes.starts(with: [0xEF, 0xBB, 0xBF]))
        let text = String(decoding: bytes, as: UTF8.self)
        XCTAssertTrue(text.contains("\"中文,\"\"English\"\"\n日本語\""))
        for note in notes.dropFirst() {
            XCTAssertTrue(text.contains("\"'" + note + "\""))
        }
        XCTAssertTrue(text.contains("\"'=1+1 | 豆腐 | coffee\""))
        XCTAssertTrue(text.contains("\"14\""))
        XCTAssertTrue(text.contains("\"42\",\"7.5\""))
        XCTAssertFalse(text.contains("tag:"))
        XCTAssertTrue(text.hasSuffix("\r\n"))
    }

    func testQuickDetailsStayBlankUntilConfirmedAndReportOmitsFutureEntries() throws {
        var data = TankData()
        let id = data.selectedID
        try data.recordFromWidget(profileID: id, small: true, pro: false, now: Demo.date.addingTimeInterval(-2))
        data.logs.append(Entry(profileID: id, date: Demo.date.addingTimeInterval(-1), detailsConfirmed: true))
        data.logs.append(Entry(profileID: id, date: Demo.date, type: 7, pain: 10,
                               bloating: true, medicine: true, detailsConfirmed: true))
        let code = data.profileCode(for: id)
        let copy = try TankStorage.decode(JSONEncoder().encode(data))
        XCTAssertEqual(copy.logs.map(\.detailsConfirmed), [false, true, true])
        let rows = String(decoding: csvData(copy.logs, days: [], profileCode: code), as: UTF8.self)
            .components(separatedBy: "\r\n").filter { !$0.isEmpty }
        guard rows.count == 4 else { return XCTFail("Expected a heading and three visits") }
        XCTAssertTrue(rows.dropFirst().allSatisfy { $0.hasPrefix("\"\(code)\",") })
        XCTAssertTrue(rows[1].hasSuffix(String(repeating: ",\"\"", count: 12)))
        XCTAssertTrue(rows[2].contains(",\"4\",\"\",\"\",\"\",\"0\",\"\(L("否"))\",\"\(L("否"))\","))
        XCTAssertTrue(rows[3].contains(",\"7\",\"\",\"\",\"\",\"10\",\"\(L("是"))\",\"\(L("是"))\","))

        data.logs.append(Entry(profileID: id, date: Demo.date.addingTimeInterval(60),
                               type: 1, medicine: true, detailsConfirmed: true))
        let stats = TankStats.evaluate(data.logs, days: [], from: Demo.date, through: Demo.date,
                                       calendar: data.calendar, now: Demo.date)
        XCTAssertEqual(stats.total, 3)
        XCTAssertEqual(stats.unconfirmedCount, 1)
        XCTAssertEqual(stats.types, [0, 0, 0, 1, 0, 0, 1])
        XCTAssertEqual(stats.painCount, 1)
        XCTAssertEqual(stats.medicineCount, 1)
    }

    func testManualReportKeepsDatesWhileRecentPresetFollowsLocalToday() throws {
        let shanghai = Day.calendar(mondayFirst: true, zone: try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai")))
        let utc = Day.calendar(mondayFirst: true, zone: try XCTUnwrap(TimeZone(secondsFromGMT: 0)))
        let instant = try XCTUnwrap(shanghai.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 1)))
        let today = CivilDay(instant, shanghai)
        let utcToday = CivilDay(instant, utc)
        let range = ReportRange.recent(7)
        let manual = range.settingStart(range.bounds(today: today).start, today: today)
        let fixed = manual.bounds(today: utcToday)
        XCTAssertEqual(Day.key(fixed.start.date(in: utc), utc), "2026-12-22")
        XCTAssertEqual(Day.key(fixed.end.date(in: utc), utc), "2026-12-28")
        XCTAssertEqual(range.bounds(today: utcToday).start.key, "2026-12-21")
        XCTAssertEqual(range.bounds(today: utcToday).end.key, "2026-12-27")
        let capped = manual.settingEnd(today.adding(days: 400), today: today).bounds(today: today)
        XCTAssertEqual(capped.start.distance(to: capped.end) + 1, ReportRange.limit)
    }

    func testLocalizedOwnerNamesAndImportedDuplicatesStayDistinct() {
        var data = TankData()
        let owner = data.current
        let child = Profile(name: "Me")
        for name in ["本人", " me ", "自分"] {
            XCTAssertTrue(data.nameIsTaken(name, for: child.id))
        }
        data.profiles.append(child)
        let code = data.profileCode(for: child.id)
        XCTAssertNotEqual(data.displayTitle(for: owner), data.displayTitle(for: child))
        XCTAssertTrue(data.displayTitle(for: child).contains(code))
        XCTAssertEqual(data.profiles.last?.name, "Me")
        XCTAssertNotEqual(code, data.profileCode(for: owner.id))
        let day = DayRecord(profileID: child.id, day: CivilDay(year: 2026, month: 12, day: 28), water: 1)
        let csv = String(decoding: csvData([], days: [day], profileCode: code), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"\(code)\",\"\(L("日常"))\",\"2026-12-28\""))
        XCTAssertTrue(String(decoding: csvData([], days: [], profileCode: code), as: UTF8.self).contains(code))
        data.profiles[0].name = "Parent"
        XCTAssertTrue(data.displayTitle(for: data.current).hasPrefix(L("本人")))
        XCTAssertTrue(data.nameIsTaken("PARENT", for: child.id))
        XCTAssertTrue(data.nameIsTaken("自分 · Parent", for: child.id))
    }

    func testDeletingProfileRemovesOnlyItsOwnCustomFoodsAndHistory() throws {
        var data = TankData()
        let owner = data.selectedID
        let child = Profile(name: "Child")
        data.profiles.append(child)
        data.selectedID = child.id
        data.customFoods = [owner: ["tag:Tea"], child.id: ["tag:Rice"]]
        data.logs = [Entry(profileID: child.id, date: Demo.date)]
        data.days = [DayRecord(profileID: child.id, day: CivilDay(Demo.date, data.calendar), foods: ["tag:Rice"])]
        data.removeProfile(child.id)
        XCTAssertEqual(data.customFoods, [owner: ["tag:Tea"]])
        XCTAssertEqual(data.selectedID, owner)
        XCTAssertTrue(data.logs.isEmpty && data.days.isEmpty)
        try data.validate()
    }

    func testUnlockKeepsVisibleOwnerAndDoesNotReselectAnImportedFamilyProfile() throws {
        var data = TankData()
        let child = Profile(name: "Family")
        data.profiles.append(child)
        data.selectedID = child.id
        XCTAssertEqual(data.activeProfile(pro: false).id, TankData.ownerID)
        XCTAssertFalse(data.reconcileSelection(wasPro: false, pro: true))
        XCTAssertEqual(data.selectedID, TankData.ownerID)
        try data.recordFromWidget(profileID: TankData.ownerID, small: true, pro: true, now: Demo.date)
        XCTAssertTrue(data.entries(for: child.id).isEmpty)

        data.selectedID = child.id
        XCTAssertFalse(data.reconcileSelection(wasPro: true, pro: true))
        XCTAssertEqual(data.selectedID, child.id)
        XCTAssertTrue(data.reconcileSelection(wasPro: true, pro: false))
        XCTAssertEqual(data.selectedID, TankData.ownerID)
        XCTAssertFalse(data.reconcileSelection(wasPro: false, pro: true))
        XCTAssertEqual(data.selectedID, TankData.ownerID)
    }

    @MainActor
    func testQuickDetailsRequireCompletionAndStaleEditsCannotRecreateADeletedEntry() async throws {
        let store = TankStore(arguments: ["-demo", "empty"])
        let quick = Entry(profileID: store.profile.id, date: store.now)
        XCTAssertTrue(store.save(quick))
        store.openLog(quick, isNew: true)
        let session = try XCTUnwrap(store.editor)
        guard case .log(let draft) = session.content else { return XCTFail("Expected a log editor") }
        draft.draft.note = "Not saved"
        store.editor = nil
        XCTAssertEqual(store.entries, [quick])
        XCTAssertFalse(quick.detailsConfirmed)

        store.openLog(quick, isNew: false)
        let reopened = try XCTUnwrap(store.editor)
        guard case .log(let review) = reopened.content else { return XCTFail("Expected a log editor") }
        XCTAssertTrue(store.save(review.confirmedEntry, replacing: review.entry))
        let saved = try XCTUnwrap(store.entries.first)
        XCTAssertTrue(saved.detailsConfirmed)
        XCTAssertEqual(saved.note, "")
        XCTAssertFalse(store.save(draft.confirmedEntry, replacing: draft.entry))
        XCTAssertTrue(store.delete(saved))
        XCTAssertFalse(store.save(saved, replacing: saved))
        XCTAssertTrue(store.entries.isEmpty)
    }

    @MainActor
    func testFutureVisitCanBeEditedThenCorrectedWithoutDuplicatingIt() async {
        let store = TankStore(arguments: ["-demo", "empty"])
        let future = Entry(profileID: store.profile.id, date: store.now.addingTimeInterval(3600))
        XCTAssertTrue(store.update { $0.logs.append(future) })
        XCTAssertEqual(store.metrics.today, 0)
        var edited = future
        edited.detailsConfirmed = true
        edited.note = "Updated"
        XCTAssertTrue(store.save(edited, replacing: future))
        XCTAssertEqual(store.metrics.today, 0)
        var changed = edited
        changed.date = store.now.addingTimeInterval(60)
        XCTAssertFalse(store.save(changed, replacing: edited))
        changed.date = store.now
        XCTAssertTrue(store.save(changed, replacing: edited))
        XCTAssertEqual(store.metrics.today, 1)
        XCTAssertEqual(store.entries, [changed])
    }

    func testDemoFixtureStatesAreValidAndStableAcrossScreens() throws {
        let names = ["home", "log", "calendar", "stats", "collection", "report", "paywall", "murky", "empty"]
        for state in names {
            let data = Demo.make(state)
            try data.validate()
            let logs = data.entries(for: data.current.id)
            XCTAssertTrue(logs.allSatisfy { $0.date <= Demo.date })
            let metrics = TankMetrics.evaluate(logs, now: Demo.date, calendar: data.calendar, pro: true)
            switch state {
            case "empty":
                XCTAssertTrue(data.logs.isEmpty)
                XCTAssertTrue(data.days.isEmpty)
                XCTAssertTrue(metrics.species.isEmpty)
            case "murky":
                XCTAssertEqual(metrics.clarity, .murky)
                XCTAssertEqual(metrics.today, 0)
                let last = try XCTUnwrap(metrics.last)
                XCTAssertEqual(Day.distance(last, Demo.date, data.calendar), 5)
            default:
                XCTAssertEqual(metrics.species.count, 30)
                XCTAssertEqual(metrics.today, 2)
                XCTAssertEqual(metrics.streak, 12)
                XCTAssertEqual(metrics.clarity, .clear)
                let first = try XCTUnwrap(data.calendar.date(byAdding: .day, value: -6, to: Demo.date))
                let week = TankStats.evaluate(logs, days: data.days, from: first,
                                              through: Demo.date, calendar: data.calendar, now: Demo.date)
                XCTAssertEqual(week.counts, [2, 1, 1, 2, 1, 2, 2])
                XCTAssertEqual(week.total, 11)
            }
        }
    }

    @MainActor
    func testRapidDemoWritesEditingAndUndoStayInMemory() async throws {
        let file = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: TankStorage.group)?
            .appendingPathComponent("Tank/tank.json")
        let before = file.flatMap { try? Data(contentsOf: $0) }
        let store = TankStore(arguments: ["-demo", "empty"])
        XCTAssertFalse(store.pro)
        XCTAssertFalse(store.showPaywall)
        XCTAssertTrue(store.entries.isEmpty)
        let id = store.profile.id
        for _ in 0..<35 {
            XCTAssertTrue(store.save(Entry(profileID: id, date: store.now)))
        }
        XCTAssertEqual(store.metrics.today, 35)
        XCTAssertEqual(store.metrics.species.count, 30)
        XCTAssertEqual(store.metrics.unlocked, Set(0..<8))
        var edited = try XCTUnwrap(store.entries.first)
        edited.note = "First, not overwritten"
        edited.type = 3
        XCTAssertTrue(store.save(edited))
        XCTAssertEqual(store.entries.count, 35)
        XCTAssertTrue(store.entries.contains(edited))
        XCTAssertTrue(store.delete(edited))
        XCTAssertEqual(store.metrics.today, 34)
        XCTAssertFalse(store.entries.contains { $0.id == edited.id })
        XCTAssertFalse(store.save(Entry(profileID: id, date: store.now.addingTimeInterval(60))))
        XCTAssertEqual(store.metrics.today, 34)
        let after = file.flatMap { try? Data(contentsOf: $0) }
        XCTAssertEqual(before, after)
    }

    @MainActor
    func testPremiumProfileSwitchAndFreeFallbackUseSeparateHistories() async {
        let child = Profile(name: "Child")
        let pro = TankStore(arguments: ["-demo", "home"])
        let owner = pro.profile.id
        let previous = pro.entries
        XCTAssertTrue(pro.pro)
        XCTAssertTrue(pro.update { $0.profiles.append(child) })
        pro.select(child.id)
        XCTAssertTrue(pro.entries.isEmpty)
        XCTAssertTrue(pro.days.isEmpty)
        let personal = Entry(profileID: child.id, date: pro.now)
        XCTAssertTrue(pro.save(personal))
        XCTAssertEqual(pro.metrics.today, 1)
        pro.select(owner)
        XCTAssertEqual(pro.entries, previous)
        XCTAssertFalse(pro.delete(personal))
        XCTAssertFalse(pro.save(personal))
        let free = TankStore(arguments: ["-demo", "empty"])
        XCTAssertTrue(free.update { data in
            data.profiles.append(child)
            data.selectedID = child.id
            data.logs.append(personal)
            data.settings.theme = 5
        })
        XCTAssertEqual(free.data.activeProfile(pro: true), child)
        XCTAssertEqual(free.data.activeProfile(pro: false).id, owner)
        XCTAssertEqual(free.profile.id, owner)
        XCTAssertEqual(free.theme, 0)
        XCTAssertTrue(free.entries.isEmpty)
        free.select(child.id)
        XCTAssertTrue(free.showPaywall)
        XCTAssertEqual(free.data.entries(for: child.id), [personal])
    }
}
