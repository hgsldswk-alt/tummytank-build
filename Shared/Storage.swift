import Darwin
import Foundation

enum TankStorageError: Error {
    case container, invalid, unavailable, tooLarge, staleSnapshot
}

extension TankData {
    func validate() throws {
        func validDate(_ date: Date) -> Bool {
            (-62_135_596_800.0..<253_402_300_800.0).contains(date.timeIntervalSince1970)
        }
        func validText(_ text: String) -> Bool {
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 64
        }
        func validTags(_ values: [String], customOnly: Bool = false) -> Bool {
            guard Set(values).count == values.count else { return false }
            return values.allSatisfy { tag in
                if !customOnly && DayRecord.foodKeys.contains(tag) { return true }
                return tag.hasPrefix("tag:") && tag.count <= 64 && validText(String(tag.dropFirst(4)))
            }
        }
        let ids = Set(profiles.map(\.id))
        let alarms = [settings.logReminder, settings.waterReminder].compactMap { $0 }
        guard version == 1, (1...5).contains(profiles.count),
              profiles.first?.id == Self.ownerID, (profiles.first?.name.count ?? 0) <= 64,
              profiles.dropFirst().allSatisfy({ validText($0.name) }),
              ids.count == profiles.count, ids.contains(selectedID),
              customFoods.allSatisfy({ ids.contains($0.key) && validTags($0.value, customOnly: true) }),
              (0..<6).contains(settings.theme),
              alarms.allSatisfy({ (0..<1440).contains($0) }),
              Set(logs.map(\.id)).count == logs.count,
              Set(days.map(\.id)).count == days.count else { throw TankStorageError.invalid }
        for entry in logs {
            guard ids.contains(entry.profileID), validDate(entry.date),
                  (1...7).contains(entry.type), (0...6).contains(entry.color),
                  (0...3).contains(entry.amount), (0...1440).contains(entry.minutes),
                  (0...10).contains(entry.pain), entry.note.count <= 4000
            else { throw TankStorageError.invalid }
        }
        var tracked: [UUID: Set<CivilDay>] = [:]
        for item in days {
            guard ids.contains(item.profileID), item.day.isValid,
                  (0...9999).contains(item.water), validTags(item.foods),
                  (0...1440).contains(item.exercise), (0...24).contains(item.sleep),
                  tracked[item.profileID, default: []].insert(item.day).inserted
            else { throw TankStorageError.invalid }
        }
    }
}

struct StorageCommit {
    let data: TankData
    let backupPending: Bool
    var revertedToOwner = false
    var resetDevicePreferences = false
}

struct RestorePreview {
    let backup: TankData
    fileprivate let snapshot: String?
    fileprivate let revision: UUID?
    fileprivate let damaged: Data?
    fileprivate let entryIDs: Set<UUID>
}

struct RestoreConflict: Error {
    let preview: RestorePreview
    let added: Int
}

private struct DevicePreferences: Codable, Equatable {
    let locked: Bool
    let quiet: Bool
    let logReminder: Int?
    let waterReminder: Int?

    init(_ settings: Settings) {
        locked = settings.locked
        quiet = settings.quiet
        logReminder = settings.logReminder
        waterReminder = settings.waterReminder
    }

    func apply(to settings: inout Settings) {
        settings.locked = locked
        settings.quiet = quiet
        settings.logReminder = logReminder
        settings.waterReminder = waterReminder
    }
}

private struct ArchiveRetry: Codable {
    let day: CivilDay
    let revision: UUID
}

enum TankStorage {
    static let group = "group.com.hgsldswk.tummytank"

    private static func shared() throws -> TankRepository {
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { throw TankStorageError.container }
        return TankRepository(root: folder.appendingPathComponent("Tank", isDirectory: true))
    }

    static func load() throws -> TankData { try shared().read() }

    @discardableResult
    static func update(_ change: (inout TankData) throws -> Void) throws -> TankData {
        try commit(change).data
    }

    static func commit(_ change: (inout TankData) throws -> Void) throws -> StorageCommit {
        try shared().commit(change)
    }

    static func snapshot(now: Date = Date()) throws { try shared().snapshot(now: now) }
    static func snapshots() throws -> [String] { try shared().snapshots() }

    static func export(snapshot: String? = nil) throws -> Data {
        try shared().export(snapshot: snapshot)
    }

    static func decode(_ bytes: Data) throws -> TankData {
        let data = try JSONDecoder().decode(TankData.self, from: bytes)
        try data.validate()
        return data
    }

    static func preview(snapshot: String) throws -> RestorePreview { try shared().preview(snapshot: snapshot) }
    static func preview(file: URL) throws -> RestorePreview {
        let backup = try BackupImport.read(file)
        return try shared().preview(backup)
    }

    static func restore(_ preview: RestorePreview, pro: Bool) throws -> StorageCommit {
        try shared().restore(preview, pro: pro)
    }
}

struct TankRepository {
    let root: URL
    private var file: URL { root.appendingPathComponent("tank.json") }
    private var deviceFile: URL { root.appendingPathComponent("Device.json") }
    private var backups: URL { root.appendingPathComponent("Backups", isDirectory: true) }
    private var retryFile: URL { root.appendingPathComponent("BackupPending.json") }
    private var recovery: URL { root.appendingPathComponent("Recovery", isDirectory: true) }

    private func withLock<T>(_ action: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let path = root.appendingPathComponent("tank.lock").path
        let fd = open(path, O_CREAT | O_RDWR, mode_t(S_IRUSR | S_IWUSR))
        guard fd >= 0 else { throw TankStorageError.unavailable }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw TankStorageError.unavailable }
        defer { flock(fd, LOCK_UN) }
        return try action()
    }

    private func contents(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    private func localPreferences() -> DevicePreferences? {
        guard let bytes = try? Data(contentsOf: deviceFile),
              let local = try? JSONDecoder().decode(DevicePreferences.self, from: bytes),
              [local.logReminder, local.waterReminder].compactMap({ $0 }).allSatisfy({ (0..<1440).contains($0) })
        else { return nil }
        return local
    }

    private var hasLocalHistory: Bool {
        [deviceFile, backups, recovery, retryFile].contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func emptyDatabase() -> TankData {
        var data = TankData()
        if let local = localPreferences() {
            local.apply(to: &data.settings)
        } else if hasLocalHistory {
            data.settings = Settings(locked: true, quiet: true)
        }
        return data
    }

    private func current() throws -> TankData {
        guard let bytes = try contents(file) else { return emptyDatabase() }
        return try TankStorage.decode(bytes)
    }

    private func write(_ bytes: Data, to destination: URL) throws {
        try bytes.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func read() throws -> TankData { try withLock { try current() } }

    @discardableResult
    func update(now: Date = Date(), _ change: (inout TankData) throws -> Void) throws -> TankData {
        try commit(now: now, change).data
    }

    func commit(now: Date = Date(), _ change: (inout TankData) throws -> Void) throws -> StorageCommit {
        try withLock {
            var data = try current()
            retryBeforeReplacing(data, now: now)
            try change(&data)
            return try persist(data, now: now)
        }
    }

    private func persist(_ value: TankData, now: Date) throws -> StorageCommit {
        var data = value
        data.revision = UUID()
        try data.validate()
        let bytes = try JSONEncoder().encode(data)
        let preferences = DevicePreferences(data.settings)
        let old = localPreferences()
        if old != preferences {
            try write(JSONEncoder().encode(preferences), to: deviceFile)
        }
        do {
            try write(bytes, to: file)
        } catch {
            if old != preferences {
                if let old { try? write(JSONEncoder().encode(old), to: deviceFile) }
                else { try? FileManager.default.removeItem(at: deviceFile) }
            }
            throw error
        }
        do {
            try archive(bytes, revision: data.revision, now: now, newCommit: true)
            return StorageCommit(data: data, backupPending: false)
        } catch {
            return StorageCommit(data: data, backupPending: true)
        }
    }

    private func names(in folder: URL, matching pattern: String) throws -> [String] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: folder.path).filter {
            $0.range(of: pattern, options: .regularExpression) != nil
        }.sorted(by: >)
    }

    private func dailyNames() throws -> [String] {
        try names(in: backups, matching: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}\.json$"#).map { String($0.dropLast(5)) }
    }

    private func recoveryNames(damaged: Bool = false) throws -> [String] {
        let suffix = damaged ? "raw" : "json"
        return try names(in: recovery, matching: #"^before-[0-9]+-[A-F0-9-]{36}\."# + suffix + "$")
    }

    private func pendingDay(_ revision: UUID) -> CivilDay? {
        guard let bytes = try? Data(contentsOf: retryFile),
              let retry = try? JSONDecoder().decode(ArchiveRetry.self, from: bytes),
              retry.revision == revision, retry.day.isValid else { return nil }
        return retry.day
    }

    private func writeDaily(_ bytes: Data, day: CivilDay) throws {
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        try write(bytes, to: backups.appendingPathComponent(day.key + ".json"))
    }

    private func retryBeforeReplacing(_ old: TankData, now: Date) {
        guard let day = pendingDay(old.revision), day != CivilDay(now, old.calendar) else { return }
        try? writeDaily(JSONEncoder().encode(old), day: day)
    }

    private func archive(_ bytes: Data, revision: UUID, now: Date, newCommit: Bool) throws {
        let today = CivilDay(now, Day.calendar(mondayFirst: true))
        let pending = newCommit ? nil : pendingDay(revision)
        var target = pending ?? today
        do {
            if target != today {
                try writeDaily(bytes, day: target)
                target = today
            }
            if newCommit || !isCurrent(today.key, revision: revision) {
                try writeDaily(bytes, day: today)
            }
            for old in try dailyNames().dropFirst(7) {
                try FileManager.default.removeItem(at: backups.appendingPathComponent(old + ".json"))
            }
            if FileManager.default.fileExists(atPath: retryFile.path) {
                try FileManager.default.removeItem(at: retryFile)
            }
        } catch {
            let retry = ArchiveRetry(day: target, revision: revision)
            try? write(JSONEncoder().encode(retry), to: retryFile)
            throw error
        }
    }

    private func isCurrent(_ key: String, revision: UUID) -> Bool {
        let url = backups.appendingPathComponent(key + ".json")
        guard let bytes = try? Data(contentsOf: url), let saved = try? TankStorage.decode(bytes) else { return false }
        return saved.revision == revision
    }

    func snapshot(now: Date = Date()) throws {
        try withLock {
            guard let bytes = try contents(file) else { return }
            let data = try TankStorage.decode(bytes)
            try archive(bytes, revision: data.revision, now: now, newCommit: false)
        }
    }

    func snapshots(now: Date = Date()) throws -> [String] {
        try withLock {
            let names = try? dailyNames()
            let copies = try? recoveryNames()
            guard names != nil || copies != nil else { throw TankStorageError.unavailable }
            var daily = names ?? []
            let today = Day.key(now, Day.calendar(mondayFirst: true))
            if FileManager.default.fileExists(atPath: file.path), let value = try? current() {
                let pending = pendingDay(value.revision)?.key
                daily.removeAll { ($0 == today || $0 == pending) && !isCurrent($0, revision: value.revision) }
            }
            return daily + (copies ?? []).map { String($0.dropLast(5)) }
        }
    }

    private func snapshotBytes(_ name: String) throws -> Data {
        if name.hasPrefix("before-") {
            guard try recoveryNames().contains(name + ".json") else { throw TankStorageError.invalid }
            return try Data(contentsOf: recovery.appendingPathComponent(name + ".json"))
        }
        guard try dailyNames().contains(name) else { throw TankStorageError.invalid }
        return try Data(contentsOf: backups.appendingPathComponent(name + ".json"))
    }

    func export(snapshot: String? = nil) throws -> Data {
        try withLock {
            if let snapshot {
                let bytes = try snapshotBytes(snapshot)
                _ = try TankStorage.decode(bytes)
                return bytes
            }
            return try JSONEncoder().encode(current())
        }
    }

    private func previous(_ bytes: Data?) throws -> TankData? {
        guard let bytes else { return emptyDatabase() }
        do { return try TankStorage.decode(bytes) }
        catch is DecodingError { return nil }
        catch TankStorageError.invalid { return nil }
    }

    private func makePreview(_ backup: TankData, snapshot: String?, old: TankData?, bytes: Data?) -> RestorePreview {
        RestorePreview(backup: backup, snapshot: snapshot, revision: old?.revision,
                       damaged: old == nil ? bytes : nil, entryIDs: Set(old?.logs.map(\.id) ?? []))
    }

    func preview(_ backup: TankData) throws -> RestorePreview {
        try backup.validate()
        return try withLock {
            let bytes = try contents(file)
            return try makePreview(backup, snapshot: nil, old: previous(bytes), bytes: bytes)
        }
    }

    private func verifiedSnapshot(_ name: String, primary: TankData?, now: Date) throws -> TankData {
        let saved = try TankStorage.decode(snapshotBytes(name))
        if let primary, primary.revision != saved.revision,
           name == Day.key(now, Day.calendar(mondayFirst: true)) || name == pendingDay(primary.revision)?.key {
            throw TankStorageError.staleSnapshot
        }
        return saved
    }

    func preview(snapshot: String, now: Date = Date()) throws -> RestorePreview {
        try withLock {
            let bytes = try contents(file)
            let old = try previous(bytes)
            let backup = try verifiedSnapshot(snapshot, primary: bytes == nil ? nil : old, now: now)
            return makePreview(backup, snapshot: snapshot, old: old, bytes: bytes)
        }
    }

    private func preserve(_ bytes: Data, damaged: Bool, now: Date) throws -> URL {
        try FileManager.default.createDirectory(at: recovery, withIntermediateDirectories: true)
        let latest = try recoveryNames(damaged: damaged).first?.split(separator: "-").dropFirst().first
        let timestamp = max(Int64(now.timeIntervalSince1970 * 1_000_000), (latest.flatMap { Int64($0) } ?? 0) + 1)
        let name = "before-\(timestamp)-\(UUID().uuidString)" + (damaged ? ".raw" : ".json")
        let url = recovery.appendingPathComponent(name)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    func restore(_ preview: RestorePreview, pro: Bool, now: Date = Date()) throws -> StorageCommit {
        try withLock {
            let bytes = try contents(file)
            let old = try previous(bytes)
            let backup = try preview.snapshot.map {
                try verifiedSnapshot($0, primary: bytes == nil ? nil : old, now: now)
            } ?? preview.backup
            guard old?.revision == preview.revision, (old == nil ? bytes : nil) == preview.damaged,
                  backup == preview.backup else {
                let fresh = makePreview(backup, snapshot: preview.snapshot, old: old, bytes: bytes)
                throw RestoreConflict(preview: fresh, added: fresh.entryIDs.subtracting(preview.entryIDs).count)
            }
            var data = backup
            let local: DevicePreferences?
            if bytes == nil && hasLocalHistory {
                local = localPreferences()
            } else {
                local = old.map { DevicePreferences($0.settings) } ?? localPreferences()
            }
            let safe = local ?? DevicePreferences(Settings(locked: true, quiet: true))
            safe.apply(to: &data.settings)
            let reverted = data.reconcileSelection(wasPro: true, pro: pro)
            let damaged = old == nil
            let saved = try bytes.map { try preserve($0, damaged: damaged, now: now) }
            if let old { retryBeforeReplacing(old, now: now) }
            var commit: StorageCommit
            do { commit = try persist(data, now: now) }
            catch {
                if let saved { try? FileManager.default.removeItem(at: saved) }
                throw error
            }
            commit.revertedToOwner = reverted
            commit.resetDevicePreferences = local == nil
            if saved != nil {
                do {
                    for oldName in try recoveryNames(damaged: damaged).dropFirst(3) {
                        try FileManager.default.removeItem(at: recovery.appendingPathComponent(oldName))
                    }
                } catch { /* Keep any extra safe copies until the next recovery. */ }
            }
            return commit
        }
    }
}
