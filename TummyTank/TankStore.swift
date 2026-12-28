import SwiftUI
import StoreKit
import WidgetKit
import LocalAuthentication
import UserNotifications

struct EditorSession: Identifiable {
    enum Content {
        case log(LogDraft)
        case daily(DailyDraft)
    }

    let id = UUID()
    let revision: UUID
    let content: Content
}

private enum LogSaveError: Error {
    case changed
}

@MainActor
final class TankStore: ObservableObject {
    @Published private(set) var data = TankData()
    @Published private(set) var now = Date()
    @Published private(set) var pro = false
    @Published private(set) var locked = false
    @Published private(set) var unavailable = false
    @Published private(set) var authenticating = false
    @Published var showPaywall = false
    @Published var errorText: String?
    @Published var product: Product?
    @Published var purchaseMessage: String?
    @Published var purchasing = false
    @Published var notificationsDenied = false
    @Published var backups: [String] = []
    @Published private(set) var backupPending = false
    @Published var arrival: UUID?
    @Published var revision = UUID()
    @Published var calendarSelection: CivilDay?
    @Published var editor: EditorSession?
    @Published var checkDraft = false
    private var suspendedEditor: EditorSession?
    private var noticeTask: Task<Void, Never>?
    private var authContext: LAContext?
    private var authGeneration = 0
    private var pendingAuth: (generation: Int, enable: Bool?)?
    private var scenePhase: ScenePhase = .inactive
    private var authenticated = false
    private var snapshotDay = ""
    private var backupRequest = UUID()
    let demo: String?

    var calendar: Calendar { data.calendar }
    var profile: Profile { data.activeProfile(pro: pro) }
    var entries: [Entry] { Array(data.entries(for: profile.id).reversed()) }
    var days: [DayRecord] {
        let id = profile.id
        return data.days.filter { $0.profileID == id }
    }
    var metrics: TankMetrics {
        TankMetrics.evaluate(data.entries(for: profile.id), now: now, calendar: calendar, pro: pro)
    }
    var theme: Int { pro ? data.settings.theme : 0 }

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        if let i = arguments.firstIndex(of: "-demo"), arguments.indices.contains(i + 1) {
            let state = arguments[i + 1]
            demo = state
            now = Demo.date
            data = Demo.make(state)
            pro = state != "paywall" && state != "empty"
        } else {
            demo = nil
            pro = AccessCache.unlocked
            reload()
        }
    }

    private func reload() {
        do {
            let latest = try TankStorage.load()
            let externallyChanged = latest.revision != data.revision
            if latest != data { data = latest }
            locked = latest.settings.locked && !authenticated
            unavailable = false
            if externallyChanged && scenePhase == .active { makeBackup() }
        } catch {
            unavailable = true
            locked = !authenticated
        }
        if locked || unavailable {
            suspendDraft()
        } else if let suspendedEditor, !checkDraft {
            if suspendedEditor.revision == data.revision {
                resolveDraft(keep: true)
            } else {
                checkDraft = true
            }
        }
    }

    func openLog(_ entry: Entry, isNew: Bool, fromCalendar: Bool = false) {
        guard !locked, !unavailable, editor == nil, entry.profileID == profile.id else { return }
        let draft = LogDraft(entry: entry, isNew: isNew, fromCalendar: fromCalendar,
                             inHistory: data.logs.contains { $0.id == entry.id })
        editor = EditorSession(revision: data.revision, content: .log(draft))
    }

    func openDaily(_ draft: DailyDraft) {
        guard !locked, !unavailable, editor == nil else { return }
        editor = EditorSession(revision: data.revision, content: .daily(draft))
    }

    private func suspendDraft() {
        if let editor {
            suspendedEditor = editor
            self.editor = nil
        }
        checkDraft = false
    }

    func resolveDraft(keep: Bool) {
        guard !locked, !unavailable else { return }
        if keep { editor = suspendedEditor }
        suspendedEditor = nil
        checkDraft = false
    }

    func sceneChanged(_ phase: ScenePhase) {
        scenePhase = phase
        if phase == .background {
            background()
        } else if phase == .active {
            activate()
            if let pendingAuth {
                self.pendingAuth = nil
                finishAuthentication(generation: pendingAuth.generation, enable: pendingAuth.enable)
            }
        }
    }

    func activate() {
        guard demo == nil else { return }
        now = Date()
        reload()
        if unavailable {
            backups = (try? TankStorage.snapshots()) ?? []
            return
        }
        let key = Day.key(now, calendar)
        if key != snapshotDay { makeBackup() }
        refreshReminders()
    }

    func tick() {
        guard demo == nil else { return }
        if !calendar.isDate(now, inSameDayAs: Date()) { activate() }
        else {
            now = Date()
            if !authenticating { reload() }
        }
    }

    private func background() {
        guard demo == nil else { return }
        authGeneration &+= 1
        pendingAuth = nil
        authenticated = false
        authContext?.invalidate()
        authContext = nil
        authenticating = false
        locked = data.settings.locked || unavailable
        if locked {
            suspendDraft()
            showPaywall = false
        }
        Maintenance.schedule()
        if !unavailable { makeBackup() }
    }

    func setPro(_ value: Bool) {
        guard demo == nil, value != pro else { return }
        let oldPro = pro
        let fallback = oldPro && profile.id != TankData.ownerID
        if !value {
            pro = false
            AccessCache.unlocked = false
        }
        if data.selectedID != TankData.ownerID {
            do {
                let commit = try TankStorage.commit { data in
                    data.reconcileSelection(wasPro: oldPro, pro: value)
                }
                data = commit.data
                setBackupPending(commit.backupPending)
            } catch {
                errorText = L("未能保存。请检查存储空间后重试。")
                if value { return }
            }
        }
        if fallback {
            arrival = nil
            notify(L("已切回本人档案。其他档案的记录仍保留。"))
        }
        pro = value
        AccessCache.unlocked = value
        if value { showPaywall = false }
        WidgetCenter.shared.reloadAllTimelines()
    }

    @discardableResult
    func update(_ change: (inout TankData) throws -> Void) -> Bool {
        do {
            if demo != nil {
                var copy = data
                try change(&copy)
                data = copy
            } else {
                guard !locked, !unavailable else { throw CocoaError(.fileReadNoPermission) }
                let wasLocked = data.settings.locked
                let commit = try TankStorage.commit(change)
                data = commit.data
                now = Date()
                if !wasLocked && data.settings.locked {
                    WidgetCenter.shared.reloadTimelines(ofKind: tankWidgetKind)
                } else {
                    WidgetCenter.shared.reloadAllTimelines()
                }
                setBackupPending(commit.backupPending)
            }
            return true
        } catch let error as DailySaveError {
            errorText = error.localizedDescription
            return false
        } catch is LogSaveError {
            errorText = L("档案或记录已变化，请核对后再试。")
            return false
        } catch {
            errorText = L("未能保存。请检查存储空间后重试。")
            return false
        }
    }

    @discardableResult
    func save(_ entry: Entry, replacing original: Entry? = nil) -> Bool {
        let unchangedTime = original?.date == entry.date && original?.id == entry.id
        guard entry.profileID == profile.id, unchangedTime || entry.date <= (demo == nil ? Date() : now) else {
            errorText = L("请检查档案和记录时间。")
            return false
        }
        var added = false
        let saved = update { data in
            guard data.activeProfile(pro: pro).id == entry.profileID else { throw LogSaveError.changed }
            if let index = data.logs.firstIndex(where: { $0.id == entry.id }) {
                guard data.logs[index].profileID == entry.profileID,
                      original == nil || data.logs[index] == original else { throw LogSaveError.changed }
                data.logs[index] = entry
            } else {
                guard original == nil else { throw LogSaveError.changed }
                data.logs.append(entry)
                added = true
            }
        }
        if saved && added { arrival = entry.id }
        return saved
    }

    @discardableResult
    func delete(_ entry: Entry) -> Bool {
        guard entry.profileID == profile.id else { return false }
        return update { data in
            guard data.activeProfile(pro: pro).id == entry.profileID,
                  let index = data.logs.firstIndex(of: entry) else { throw LogSaveError.changed }
            data.logs.remove(at: index)
        }
    }

    func select(_ id: UUID) {
        guard pro || id == TankData.ownerID else { showPaywall = true; return }
        if update({ data in
            if data.profiles.contains(where: { $0.id == id }) { data.selectedID = id }
        }) { arrival = nil }
    }

    func makeBackup() {
        guard demo == nil else { return }
        let ticket = UUID()
        backupRequest = ticket
        snapshotDay = Day.key(Date(), calendar)
        backups.removeAll { $0 == snapshotDay }
        Task {
            do {
                let names = try await Task.detached(priority: .utility) {
                    try TankStorage.snapshot()
                    return try TankStorage.snapshots()
                }.value
                if ticket == backupRequest {
                    backups = names
                    setBackupPending(false)
                }
            } catch {
                guard ticket == backupRequest else { return }
                backups = (try? TankStorage.snapshots()) ?? []
                setBackupPending(true)
            }
        }
    }

    private func notify(_ message: String) {
        errorText = [errorText, message].compactMap { $0 }.joined(separator: "\n")
    }

    private func setBackupPending(_ pending: Bool) {
        backupPending = pending
        guard pending else { return }
        backupRequest = UUID()
        let key = Day.key(Date(), calendar)
        backups.removeAll { $0 == key }
        snapshotDay = ""
    }

    func restore(_ preview: RestorePreview) throws {
        guard demo == nil, !locked else { throw CocoaError(.fileReadNoPermission) }
        let commit = try TankStorage.restore(preview, pro: pro)
        data = commit.data
        unavailable = false
        now = Date()
        arrival = nil
        calendarSelection = nil
        editor = nil
        suspendedEditor = nil
        checkDraft = false
        revision = UUID()
        locked = data.settings.locked && !authenticated
        WidgetCenter.shared.reloadAllTimelines()
        notify(L("备份已恢复"))
        if commit.revertedToOwner { notify(L("已切回本人档案。其他档案的记录仍保留。")) }
        if commit.resetDevicePreferences { notify(L("无法读取本机设置。已启用应用锁，请重新设置提醒。")) }
        setBackupPending(commit.backupPending)
        refreshReminders()
        makeBackup()
    }

    func authenticate(enable: Bool? = nil) async {
        guard demo == nil, scenePhase == .active, !authenticating else { return }
        if enable == true && !pro { showPaywall = true; return }
        let generation = authGeneration
        authenticating = true
        let context = LAContext()
        authContext = context
        defer {
            if authContext === context {
                authContext = nil
                authenticating = false
            }
        }
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            errorText = L("请先在系统设置中启用设备密码。")
            return
        }
        do {
            guard try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                    localizedReason: L("验证身份以保护你的鱼缸")) else { return }
            guard generation == authGeneration, authContext === context else { return }
            if scenePhase == .inactive { pendingAuth = (generation, enable) }
            else { finishAuthentication(generation: generation, enable: enable) }
        } catch let error as LAError where [LAError.Code.userCancel, .systemCancel, .appCancel].contains(error.code) {
            return
        } catch {
            if generation == authGeneration { errorText = L("未能验证身份，请重试。") }
        }
    }

    private func finishAuthentication(generation: Int, enable: Bool?) {
        guard generation == authGeneration, scenePhase == .active else { return }
        if let enable {
            guard !enable || pro else { showPaywall = true; return }
            if update({ $0.settings.locked = enable }) { authenticated = enable }
        } else {
            authenticated = true
            reload()
        }
    }

    func refreshReminders() {
        guard demo == nil else { return }
        let settings = data.settings
        let previous = noticeTask
        previous?.cancel()
        noticeTask = Task {
            await previous?.value
            do {
                let result = try await Reminders.refresh(settings)
                try Task.checkCancellation()
                notificationsDenied = result.denied
                if !result.failures.isEmpty {
                    notify(F("未能更新以下提醒：%@", result.failures.joined(separator: " · ")))
                }
            } catch is CancellationError { return }
            catch { errorText = L("提醒未能设置，请稍后重试。") }
        }
    }
}
