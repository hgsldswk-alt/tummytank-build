import Dispatch
import Foundation
import XCTest
@testable import TummyTank

final class StorageTests: XCTestCase {
    private let owner = TankData.ownerID
    private let cal = Day.calendar(mondayFirst: true)

    private func repository() -> TankRepository {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
                                                                                   isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return TankRepository(root: folder)
    }

    private func date(_ day: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 2, day: day, hour: 12))!
    }

    func testDefaultEntryAndProfileIsolation() throws {
        var data = TankData()
        XCTAssertEqual(data.selectedID, TankData().selectedID)
        XCTAssertEqual(data.current.name, "")
        let child = Profile(name: "A")
        data.profiles.append(child)
        data.selectedID = child.id
        let first = Entry(profileID: owner, date: date(1))
        let second = Entry(profileID: owner, date: date(2))
        let third = Entry(profileID: child.id, date: date(2))
        data.logs = [second, third, first]
        try data.validate()
        XCTAssertEqual(first.type, 4)
        XCTAssertEqual(first.pain, 0)
        XCTAssertFalse(first.bloating)
        XCTAssertFalse(first.medicine)
        XCTAssertEqual(data.entries(for: owner), [first, second])
        XCTAssertEqual(data.entries(for: child.id), [third])
        XCTAssertEqual(data.activeProfile(pro: false).id, owner)
        XCTAssertEqual(data.activeProfile(pro: true), child)
        data.profiles += [Profile(name: "B"), Profile(name: "C"), Profile(name: "D")]
        XCTAssertNoThrow(try data.validate())
        data.profiles.append(Profile(name: "E"))
        XCTAssertThrowsError(try data.validate())
    }

    func testParallelCheckInsAndSettingEditsMergeWithoutOverwriting() throws {
        let repo = repository()
        let other = TankRepository(root: repo.root)
        let entry = Entry(profileID: owner, date: date(1))
        try repo.update { $0.logs.append(entry) }
        DispatchQueue.concurrentPerform(iterations: 16) { index in
            let writer = index.isMultiple(of: 2) ? repo : other
            do {
                try writer.update { data in
                    let time = entry.date.addingTimeInterval(Double(index + 1))
                    data.logs.append(Entry(profileID: data.selectedID, date: time))
                    if index == 5 { data.settings.theme = 4 }
                }
            } catch { XCTFail("Shared write failed: \(error)") }
        }
        let result = try other.read()
        XCTAssertEqual(result.logs.count, 17)
        XCTAssertEqual(Set(result.logs.map(\.id)).count, 17)
        XCTAssertEqual(result.settings.theme, 4)
        XCTAssertEqual(result.logs.first, entry)
    }

    func testDailyRetentionAndRecoveringFromAnOlderSnapshot() throws {
        let repo = repository()
        try repo.snapshot(now: date(1))
        XCTAssertTrue(try repo.snapshots(now: date(1)).isEmpty)
        for day in 1...10 {
            try repo.update(now: date(day)) { data in
                data.logs.append(Entry(profileID: owner, date: date(day)))
            }
            try repo.snapshot(now: date(day))
            try repo.snapshot(now: date(day))
        }
        let names = try repo.snapshots(now: date(10))
        XCTAssertEqual(names.count, 7)
        XCTAssertEqual(names.first, "2026-02-10")
        XCTAssertEqual(names.last, "2026-02-04")
        XCTAssertThrowsError(try repo.export(snapshot: "2026-02-03"))
        XCTAssertThrowsError(try repo.export(snapshot: "../tank"))
        let saved = try TankStorage.decode(repo.export(snapshot: "2026-02-04"))
        XCTAssertEqual(saved.logs.count, 4)
        let preview = try repo.preview(snapshot: "2026-02-04", now: date(10))
        let restore = try repo.restore(preview, pro: true, now: date(10))
        XCTAssertNotEqual(restore.data.revision, saved.revision)
        XCTAssertEqual(try repo.read().logs, saved.logs)
        try repo.update(now: date(10)) { $0.settings.mondayFirst.toggle() }
        for day in 11...19 { try repo.snapshot(now: date(day)) }
        let all = try repo.snapshots(now: date(19))
        XCTAssertEqual(all.count, 8)
        let recovery = try XCTUnwrap(all.first { $0.hasPrefix("before-") })
        let beforeRestore = try TankStorage.decode(repo.export(snapshot: recovery))
        XCTAssertEqual(beforeRestore.logs.count, 10)
        let rollback = try repo.preview(snapshot: recovery, now: date(19))
        XCTAssertEqual(try repo.restore(rollback, pro: false, now: date(19)).data.logs.count, 10)
    }

    func testRecoveryRotationRetainsOnlyThreeIndependentVersions() throws {
        let repo = repository()
        for count in 1...5 {
            try repo.update(now: date(1)) { data in
                data.logs = (0..<count).map { _ in Entry(profileID: owner, date: date(1)) }
            }
            _ = try repo.restore(repo.preview(TankData()), pro: true, now: date(1))
        }
        let names = try repo.snapshots(now: date(1)).filter { $0.hasPrefix("before-") }
        let counts = try names.map { try repo.preview(snapshot: $0, now: date(1)).backup.logs.count }
        XCTAssertEqual(counts, [5, 4, 3])
    }

    func testWidgetChangesInvalidatePreviewAndReloadTheSameDailyName() throws {
        let repo = repository()
        let initial = try repo.update(now: date(1)) { $0.settings.theme = 3 }
        let local = try repo.preview(snapshot: "2026-02-01", now: date(1))
        let external = try repo.preview(TankData())
        let widget = TankRepository(root: repo.root)
        let latest = try widget.update(now: date(1)) {
            try $0.recordFromWidget(profileID: owner, small: true, pro: false, now: date(1))
        }
        XCTAssertNotEqual(initial.revision, latest.revision)
        XCTAssertThrowsError(try repo.restore(local, pro: false, now: date(1))) { error in
            let conflict = error as? RestoreConflict
            XCTAssertEqual(conflict?.added, 1)
            XCTAssertEqual(conflict?.preview.backup, latest)
        }
        XCTAssertEqual(try repo.read(), latest)
        XCTAssertEqual(try repo.snapshots(now: date(1)), ["2026-02-01"])
        do {
            _ = try repo.restore(external, pro: false, now: date(1))
            XCTFail("Stale preview accepted")
        } catch let conflict as RestoreConflict {
            XCTAssertEqual(conflict.added, 1)
            XCTAssertEqual(try repo.read(), latest)
            let restored = try repo.restore(conflict.preview, pro: false, now: date(1))
            XCTAssertTrue(restored.data.logs.isEmpty)
        }
    }

    func testSettingsOnlyChangeAlsoRequiresNewConfirmation() throws {
        let repo = repository()
        let preview = try repo.preview(TankData())
        let changed = try repo.update { $0.settings.locked = true }
        XCTAssertThrowsError(try repo.restore(preview, pro: false)) {
            XCTAssertEqual(($0 as? RestoreConflict)?.added, 0)
        }
        XCTAssertEqual(try repo.read(), changed)
    }

    func testFreeRestoreKeepsFamilyHistoryButCannotReselectChildOnUnlock() throws {
        let repo = repository()
        let child = Profile(name: "A")
        var data = TankData()
        data.profiles.append(child)
        data.selectedID = child.id
        data.logs = [Entry(profileID: child.id, date: date(1))]
        let commit = try repo.restore(repo.preview(data), pro: false)
        XCTAssertTrue(commit.revertedToOwner)
        let latest = try repo.read()
        XCTAssertEqual(latest.selectedID, owner)
        XCTAssertEqual(latest.activeProfile(pro: true).id, owner)
        XCTAssertEqual(latest.entries(for: child.id), data.logs)
    }

    func testDailyFailureDoesNotRepeatTapAndRetryRepairsSameDayRevision() throws {
        let repo = repository()
        let fm = FileManager.default
        let original = try repo.update(now: date(2)) { $0.settings.theme = 1 }
        let preview = try repo.preview(snapshot: "2026-02-02", now: date(2))
        let folder = repo.root.appendingPathComponent("Backups")
        let parked = repo.root.appendingPathComponent("Held")
        try fm.moveItem(at: folder, to: parked)
        try Data([1]).write(to: folder)
        let result = try repo.commit(now: date(2)) {
            try $0.recordFromWidget(profileID: owner, small: true, pro: false, now: date(2))
        }
        XCTAssertTrue(result.backupPending)
        let retry = repo.root.appendingPathComponent("BackupPending.json")
        XCTAssertTrue(fm.fileExists(atPath: retry.path))
        XCTAssertEqual(try repo.read().logs.count, 1)
        try fm.removeItem(at: folder)
        try fm.moveItem(at: parked, to: folder)
        XCTAssertEqual(try TankStorage.decode(repo.export(snapshot: "2026-02-02")).revision, original.revision)
        XCTAssertTrue(try repo.snapshots(now: date(2)).isEmpty)
        XCTAssertThrowsError(try repo.preview(snapshot: "2026-02-02", now: date(2)))
        XCTAssertThrowsError(try repo.restore(preview, pro: false, now: date(2)))
        try repo.snapshot(now: date(2))
        XCTAssertFalse(fm.fileExists(atPath: retry.path))
        XCTAssertEqual(try repo.snapshots(now: date(2)), ["2026-02-02"])
        XCTAssertEqual(try repo.preview(snapshot: "2026-02-02", now: date(2)).backup, result.data)
        XCTAssertEqual(try repo.read().logs.count, 1)
    }

    func testBackupRetryAcrossMidnightRepairsOnlyThePendingRevision() throws {
        let repo = repository()
        let folder = repo.root.appendingPathComponent("Backups")
        _ = try repo.read()
        try Data([1]).write(to: folder)
        let pending = try repo.commit(now: date(2)) { $0.settings.theme = 4 }
        XCTAssertTrue(pending.backupPending)
        try FileManager.default.removeItem(at: folder)
        let reopened = TankRepository(root: repo.root)
        try reopened.snapshot(now: date(3))
        XCTAssertEqual(try reopened.snapshots(now: date(3)), ["2026-02-03", "2026-02-02"])
        XCTAssertEqual(try reopened.preview(snapshot: "2026-02-02", now: date(3)).backup, pending.data)
    }

    func testFirstTapAfterMidnightRepairsPreviousDayBeforeChangingRevision() throws {
        let repo = repository()
        let folder = repo.root.appendingPathComponent("Backups")
        _ = try repo.read()
        try Data([1]).write(to: folder)
        let yesterday = try repo.commit(now: date(2)) { $0.settings.theme = 4 }
        XCTAssertTrue(yesterday.backupPending)
        try FileManager.default.removeItem(at: folder)
        let today = try repo.commit(now: date(3)) {
            try $0.recordFromWidget(profileID: owner, small: true, pro: false, now: date(3))
        }
        XCTAssertFalse(today.backupPending)
        XCTAssertEqual(try repo.preview(snapshot: "2026-02-02", now: date(3)).backup, yesterday.data)
        XCTAssertEqual(try repo.preview(snapshot: "2026-02-03", now: date(3)).backup, today.data)
    }

    func testExportRoundTripPreservesHistoryButNotDevicePreferences() throws {
        let source = repository()
        let target = repository()
        let saved = try source.update { data in
            let child = Profile(name: "A")
            data.profiles.append(child)
            data.selectedID = child.id
            data.customFoods = [owner: ["tag:rice"]]
            data.days = [DayRecord(profileID: owner, day: CivilDay(date(3), cal), water: 21,
                                   foods: ["tag:rice"], exercise: 60, sleep: 7.5)]
            data.logs = [Entry(profileID: child.id, date: date(3), type: 5, color: 4, amount: 2,
                               minutes: 17, pain: 3, bloating: true, medicine: true, note: "note")]
            data.settings = Settings(theme: 5, mondayFirst: false, quiet: true, logReminder: 123)
        }
        try target.update { data in
            data.settings = Settings(locked: true, waterReminder: 420)
        }
        let bytes = try source.export()
        let imported = try TankStorage.decode(bytes)
        XCTAssertEqual(saved, imported)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("tankUnlocked"))
        let result = try target.restore(target.preview(imported), pro: true).data
        XCTAssertEqual(result.logs, saved.logs)
        XCTAssertEqual(result.days, saved.days)
        XCTAssertEqual(result.current, saved.current)
        XCTAssertEqual(result.customFoods, saved.customFoods)
        XCTAssertEqual(result.settings.theme, 5)
        XCTAssertFalse(result.settings.mondayFirst)
        XCTAssertTrue(result.settings.locked)
        XCTAssertFalse(result.settings.quiet)
        XCTAssertNil(result.settings.logReminder)
        XCTAssertEqual(result.settings.waterReminder, 420)
        XCTAssertEqual(try target.read(), result)
    }

    func testRejectedMutationsAndInvalidImportsDoNotAlterStoredFile() throws {
        let repo = repository()
        let original = try repo.update { data in
            data.logs = [Entry(profileID: owner, date: date(3))]
            data.days = [DayRecord(profileID: owner, day: CivilDay(date(3), cal))]
        }
        XCTAssertThrowsError(try TankStorage.decode(Data("{}".utf8)))
        XCTAssertThrowsError(try repo.update { $0.settings.theme = 6 })
        XCTAssertThrowsError(try repo.update { $0.settings.waterReminder = 1440 })
        XCTAssertThrowsError(try repo.update { $0.logs[0].type = 8 })
        XCTAssertThrowsError(try repo.update { $0.logs[0].pain = -1 })
        XCTAssertThrowsError(try repo.update { $0.logs[0].amount = 4 })
        XCTAssertThrowsError(try repo.update { $0.logs[0].color = 7 })
        XCTAssertThrowsError(try repo.update { $0.logs[0].minutes = -1 })
        XCTAssertThrowsError(try repo.update { $0.logs[0].profileID = UUID() })
        XCTAssertThrowsError(try repo.update { $0.logs.append(original.logs[0]) })
        XCTAssertThrowsError(try repo.update { $0.days.append(DayRecord(profileID: owner, day: CivilDay(date(3), cal))) })
        XCTAssertThrowsError(try repo.update { $0.days[0].day = CivilDay(year: 2026, month: 2, day: 29) })
        XCTAssertThrowsError(try repo.update { $0.days[0].water = -1 })
        XCTAssertThrowsError(try repo.update { $0.days[0].exercise = -1 })
        XCTAssertThrowsError(try repo.update { $0.days[0].sleep = 25 })
        XCTAssertThrowsError(try repo.update { $0.customFoods[owner] = ["tag:a", "tag:a"] })
        XCTAssertThrowsError(try repo.update { $0.customFoods[owner] = ["veg"] })
        XCTAssertThrowsError(try repo.update { $0.customFoods[UUID()] = ["tag:a"] })
        XCTAssertThrowsError(try repo.update { $0.days[0].foods = ["tag:  "] })
        XCTAssertThrowsError(try repo.update { $0.selectedID = UUID() })
        XCTAssertThrowsError(try repo.update { $0.profiles.removeAll() })
        var invalid = original
        invalid.version = 999
        XCTAssertThrowsError(try repo.preview(invalid))
        XCTAssertThrowsError(try TankStorage.decode(JSONEncoder().encode(invalid)))
        XCTAssertEqual(try repo.read(), original)
    }

    func testCorruptionCannotBeSilentlyOverwrittenByAWidget() throws {
        let repo = repository()
        let saved = try repo.update(now: date(1)) { data in
            data.logs.append(Entry(profileID: owner, date: date(1)))
        }
        try repo.update(now: date(2)) {
            $0.settings = Settings(locked: true, quiet: true, logReminder: 600, waterReminder: 610)
        }
        let broken = Data("{".utf8)
        let url = repo.root.appendingPathComponent("tank.json")
        try broken.write(to: url, options: .atomic)
        XCTAssertThrowsError(try repo.read())
        XCTAssertThrowsError(try repo.update { $0.logs.removeAll() })
        XCTAssertEqual(try Data(contentsOf: url), broken)
        let archive = try repo.export(snapshot: "2026-02-01")
        let result = try repo.restore(repo.preview(TankStorage.decode(archive)), pro: true, now: date(2))
        XCTAssertFalse(result.resetDevicePreferences)
        XCTAssertEqual(try repo.read().logs, saved.logs)
        XCTAssertEqual(result.data.settings, Settings(locked: true, quiet: true, logReminder: 600, waterReminder: 610))
        let copies = try FileManager.default.contentsOfDirectory(at: repo.root.appendingPathComponent("Recovery"),
                                                                 includingPropertiesForKeys: nil)
        let raw = try XCTUnwrap(copies.first { $0.pathExtension == "raw" })
        XCTAssertEqual(try Data(contentsOf: raw), broken)
    }

    func testMissingDeviceMirrorAndCorruptMainFailClosed() throws {
        let repo = repository()
        var external = TankData()
        external.settings = Settings(locked: false, quiet: false, logReminder: 123, waterReminder: 456)
        try repo.update { $0.settings.locked = true }
        try FileManager.default.removeItem(at: repo.root.appendingPathComponent("Device.json"))
        var invalid = TankData()
        invalid.settings.theme = -1
        try JSONEncoder().encode(invalid).write(to: repo.root.appendingPathComponent("tank.json"))
        let commit = try repo.restore(repo.preview(external), pro: true)
        XCTAssertTrue(commit.resetDevicePreferences)
        XCTAssertEqual(commit.data.settings, Settings(locked: true, quiet: true))
    }

    func testRemainingBackupsProtectAMissingDatabaseWhenTheDeviceMirrorIsAlsoGone() throws {
        let repo = repository()
        XCTAssertFalse(try repo.read().settings.locked)
        try repo.update(now: date(2)) { $0.settings.waterReminder = 555 }
        for name in ["tank.json", "Device.json"] {
            try FileManager.default.removeItem(at: repo.root.appendingPathComponent(name))
        }
        XCTAssertTrue(try repo.read().settings.locked)
        let preview = try repo.preview(snapshot: "2026-02-02", now: date(2))
        let restored = try repo.restore(preview, pro: false, now: date(2))
        XCTAssertTrue(restored.resetDevicePreferences)
        XCTAssertTrue(restored.data.settings.locked)
        XCTAssertNil(restored.data.settings.waterReminder)
    }

    func testMissingOrUnreadableMainStillAllowsTodayAsRecoverySource() throws {
        let repo = repository()
        let saved = try repo.update(now: date(2)) { $0.settings.locked = true }
        let url = repo.root.appendingPathComponent("tank.json")
        try FileManager.default.removeItem(at: url)
        XCTAssertEqual(try repo.snapshots(now: date(2)), ["2026-02-02"])
        let missing = try repo.preview(snapshot: "2026-02-02", now: date(2))
        XCTAssertEqual(missing.backup, saved)
        try Data("{".utf8).write(to: url)
        XCTAssertThrowsError(try repo.restore(missing, pro: true, now: date(2)))
        let damaged = try repo.preview(snapshot: "2026-02-02", now: date(2))
        XCTAssertTrue(try repo.restore(damaged, pro: true, now: date(2)).data.settings.locked)
    }

    func testLocalSnapshotRemovedOrCorruptedAfterPreviewCannotBeRestored() throws {
        let repo = repository()
        let saved = try repo.update(now: date(2)) { $0.settings.theme = 3 }
        let pending = try repo.preview(snapshot: "2026-02-02", now: date(2))
        let source = repo.root.appendingPathComponent("Backups/2026-02-02.json")
        try Data("{".utf8).write(to: source)
        XCTAssertThrowsError(try repo.restore(pending, pro: true, now: date(2)))
        try FileManager.default.removeItem(at: source)
        XCTAssertThrowsError(try repo.restore(pending, pro: true, now: date(2)))
        XCTAssertEqual(try repo.read(), saved)
        try repo.snapshot(now: date(2))
        XCTAssertEqual(try repo.preview(snapshot: "2026-02-02", now: date(2)).backup, saved)
    }

    func testRecoveryCopyFailureAbortsReplacementEvenWhenMainIsCorrupt() throws {
        let repo = repository()
        let initial = try repo.update { $0.settings.quiet = true }
        try Data([1]).write(to: repo.root.appendingPathComponent("Recovery"))
        XCTAssertThrowsError(try repo.restore(repo.preview(TankData()), pro: true))
        XCTAssertEqual(try repo.read(), initial)
        let url = repo.root.appendingPathComponent("tank.json")
        let broken = Data("{".utf8)
        try broken.write(to: url)
        XCTAssertThrowsError(try repo.restore(repo.preview(TankData()), pro: true))
        XCTAssertEqual(try Data(contentsOf: url), broken)
    }

    func testExternalImportBoundsFileAndIndividualStringsBeforeDecoding() throws {
        let repo = repository()
        let saved = try repo.update { $0.logs = [Entry(profileID: owner, date: date(3), note: "\"{[🌱]}\"")] }
        let url = repo.root.appendingPathComponent("external.json")
        try repo.export().write(to: url)
        XCTAssertEqual(try BackupImport.read(url), saved)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(BackupImport.byteLimit + 1))
        try handle.close()
        XCTAssertThrowsError(try BackupImport.read(url)) { error in
            guard case TankStorageError.tooLarge = error else { return XCTFail("Unexpected error: \(error)") }
        }
        let longField = String(repeating: "a", count: 100_000)
        try Data("{\"note\":\"\(longField)\"}".utf8).write(to: url)
        XCTAssertThrowsError(try BackupImport.read(url)) { error in
            guard case TankStorageError.tooLarge = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertEqual(try repo.read(), saved)
    }
}
