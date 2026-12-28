import SwiftUI
import UserNotifications
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        List {
            Section {
                NavigationLink { ProfilesView() } label: {
                    LabeledContent {
                        Text(store.data.displayTitle(for: store.profile)).lineLimit(1)
                    } label: { Label(L("管理档案"), systemImage: "person.2.fill") }
                }
                NavigationLink { ThemesView() } label: {
                    LabeledContent {
                        Text(themeName(store.theme))
                    } label: {
                        Label {
                            Text(L("鱼缸主题"))
                        } icon: {
                            Art.image("TabTank").renderingMode(scheme == .dark ? .template : .original)
                                .resizable().scaledToFit().foregroundStyle(Color.ocean)
                                .frame(width: 25, height: 25).accessibilityHidden(true)
                        }
                    }
                }
                Picker(selection: Binding(get: { store.data.settings.mondayFirst }, set: { on in
                    store.update { $0.settings.mondayFirst = on }
                })) {
                    Text(L("周一")).tag(true)
                    Text(L("周日")).tag(false)
                } label: { Label(L("每周开始于"), systemImage: "calendar") }
                NavigationLink { RemindersView() } label: {
                    Label {
                        Text(L("每日提醒"))
                    } icon: {
                        Art.image("AlarmClock").resizable().scaledToFit()
                            .frame(width: 26, height: 26).accessibilityHidden(true)
                    }
                }
                NavigationLink { PrivacyView() } label: {
                    Label(L("应用锁与图标"), systemImage: "lock.shield.fill")
                }
                NavigationLink { WidgetGuide() } label: {
                    Label(L("小组件"), systemImage: "rectangle.stack.fill")
                }
            }
            .listRowBackground(Color.foam)
            Section {
                NavigationLink { ReportView() } label: {
                    Label(L("就诊报告"), systemImage: "doc.text.fill")
                }
                NavigationLink { BackupView() } label: {
                    Label(L("备份与导出"), systemImage: "externaldrive.fill")
                }
            } footer: {
                Text(L("数据不上传到任何服务器。换机或卸载前请导出完整备份。")).foregroundStyle(Color.abyss)
            }
            .listRowBackground(Color.foam)
            Section {
                if store.pro {
                    Label(L("已解锁高级版"), systemImage: "checkmark.seal.fill").foregroundStyle(Color.ocean)
                } else {
                    Button { store.showPaywall = true } label: {
                        Label(L("解锁高级版"), systemImage: "sparkles")
                    }
                }
                Button(L("恢复购买")) { Task { await store.purchase(restore: true) } }
                    .disabled(store.purchasing || store.demo != nil)
                if store.purchasing { ProgressView() }
                if let message = store.purchaseMessage { Text(message).font(.footnote) }
            } footer: {
                Text(L("记录工具，不是医疗器械；身体不适请看医生。")).foregroundStyle(Color.abyss)
                    .padding(.vertical, 10)
            }
            .listRowBackground(Color.foam)
        }
        .environment(\.defaultMinListRowHeight, 52)
        .tankPage().navigationTitle(L("设置"))
    }
}

struct PrivacyView: View {
    @EnvironmentObject private var store: TankStore
    @State private var changingIcon = false
    @State private var quiet = UIApplication.shared.alternateIconName == "QuietIcon"

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { store.data.settings.locked }, set: { on in
                    Task { await store.authenticate(enable: on) }
                })) { Label(L("应用锁"), systemImage: "lock.fill") }
                    .disabled(store.authenticating || store.demo != nil)
            } footer: {
                Text(L("打开时或从后台返回时用面容、指纹或设备密码解锁。切到后台时始终遮盖画面。"))
                    .foregroundStyle(Color.abyss)
            }
            .listRowBackground(Color.foam)
            Section {
                Toggle(isOn: Binding(get: { quiet }, set: changeIcon)) {
                    Label(L("低调图标"), systemImage: "water.waves")
                }
                .disabled(changingIcon || store.demo != nil)
            } footer: {
                Text(L("主屏幕名称固定为「鱼缸」。可将小鱼图标换成简洁的水纹。")).foregroundStyle(Color.abyss)
            }
            .listRowBackground(Color.foam)
        }
        .tankPage().navigationTitle(L("应用锁与图标")).navigationBarTitleDisplayMode(.inline)
    }

    private func changeIcon(_ enabled: Bool) {
        if enabled && !store.pro { store.showPaywall = true; return }
        guard UIApplication.shared.supportsAlternateIcons else {
            store.errorText = L("此设备暂不支持更换图标。")
            return
        }
        changingIcon = true
        Task { @MainActor in
            defer { changingIcon = false }
            do {
                try await UIApplication.shared.setAlternateIconName(enabled ? "QuietIcon" : nil)
                quiet = UIApplication.shared.alternateIconName == "QuietIcon"
                store.update { $0.settings.quiet = quiet }
            } catch { store.errorText = L("图标未能更换，请稍后重试。") }
        }
    }
}

private struct RemindersView: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.openURL) private var openURL
    @State private var requesting = false

    var body: some View {
        List {
            if store.notificationsDenied {
                Section {
                    HStack(spacing: 16) {
                        Art.image("AlarmClock").resizable().scaledToFit()
                            .frame(width: 66, height: 66).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L("提醒没开，可在设置里打开")).font(.subheadline)
                            Button(L("打开系统设置")) {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                        }
                    }.padding(.vertical, 8)
                }
                .listRowBackground(Color.foam)
            }
            reminder(L("提醒记录"), key: \.logReminder, preset: 8 * 60)
            reminder(L("提醒喝水"), key: \.waterReminder, preset: 10 * 60)
        }
        .disabled(requesting || store.demo != nil)
        .tankPage().navigationTitle(L("每日提醒")).navigationBarTitleDisplayMode(.inline)
    }

    private func reminder(_ title: String, key: WritableKeyPath<Settings, Int?>, preset: Int) -> some View {
        let value = store.data.settings[keyPath: key]
        return Section {
            Toggle(title, isOn: Binding(get: { value != nil }, set: { enabled in
                if enabled { authorize(key, preset) } else { save(key, nil) }
            }))
            if let value {
                DatePicker(L("每天"), selection: Binding(get: {
                    store.calendar.date(bySettingHour: value / 60, minute: value % 60, second: 0,
                                        of: store.now) ?? store.now
                }, set: { time in
                    let cal = store.calendar
                    save(key, cal.component(.hour, from: time) * 60 + cal.component(.minute, from: time))
                }), displayedComponents: .hourAndMinute)
            }
        }
        .listRowBackground(Color.foam)
    }

    private func authorize(_ key: WritableKeyPath<Settings, Int?>, _ minute: Int) {
        guard store.demo == nil else { return }
        requesting = true
        Task { @MainActor in
            defer { requesting = false }
            do {
                let grant = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                store.notificationsDenied = !grant
                if grant { save(key, minute) }
            } catch { store.errorText = L("提醒未能设置，请稍后重试。") }
        }
    }

    private func save(_ key: WritableKeyPath<Settings, Int?>, _ value: Int?) {
        if store.update({ $0.settings[keyPath: key] = value }) { store.refreshReminders() }
    }
}
