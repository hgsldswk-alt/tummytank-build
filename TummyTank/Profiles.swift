import SwiftUI

extension TankData {
    private static let ownerTitles = Bundle.main.localizations.compactMap { language -> String? in
        guard let path = Bundle.main.path(forResource: language, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return nil }
        return bundle.localizedString(forKey: "本人", value: nil, table: nil)
    }

    private static func sameName(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedCaseInsensitiveCompare(b.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }

    func nameIsTaken(_ name: String, for id: UUID) -> Bool {
        if id != Self.ownerID {
            let owner = profiles.first?.name ?? ""
            for title in Self.ownerTitles {
                if Self.sameName(name, title) || (!owner.isEmpty && Self.sameName(name, title + " · " + owner)) {
                    return true
                }
            }
        }
        return profiles.contains { $0.id != id && Self.sameName($0.title, name) }
    }

    func profileCode(for id: UUID) -> String {
        let suffix = String(id.uuidString.suffix(8))
        let matches = profiles.map(\.id).filter { $0.uuidString.hasSuffix(suffix) }
            .sorted { $0.uuidString < $1.uuidString }
        let code = "P-" + suffix
        guard matches.count > 1, let index = matches.firstIndex(of: id) else { return code }
        return code + "-" + String(index + 1)
    }

    func displayTitle(for profile: Profile) -> String {
        if profile.id == Self.ownerID {
            return profile.name.isEmpty ? L("本人") : L("本人") + " · " + profile.name
        }
        if nameIsTaken(profile.title, for: profile.id) {
            return profileCode(for: profile.id) + " · " + profile.title
        }
        return profile.title
    }

    mutating func removeProfile(_ id: UUID) {
        guard id != Self.ownerID else { return }
        profiles.removeAll { $0.id == id }
        logs.removeAll { $0.profileID == id }
        days.removeAll { $0.profileID == id }
        customFoods.removeValue(forKey: id)
        if selectedID == id { selectedID = Self.ownerID }
    }
}

struct DraftProfile: View {
    @EnvironmentObject private var store: TankStore
    let id: UUID

    var body: some View {
        if let profile = store.data.profiles.first(where: { $0.id == id }) {
            Label(store.data.displayTitle(for: profile), systemImage: "person.crop.circle")
                .font(.subheadline.bold()).foregroundStyle(Color.abyss)
            if store.profile.id != id {
                if store.pro || id == TankData.ownerID {
                    Button(L("切回原档案")) { store.select(id) }
                } else {
                    Text(L("档案或访问权限已变化。请恢复权限后再试，或取消编辑。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(L("恢复购买")) { Task { await store.purchase(restore: true) } }
                        .disabled(store.purchasing || store.demo != nil)
                    if let message = store.purchaseMessage { Text(message).font(.footnote) }
                }
            }
        }
    }
}

struct ProfilesView: View {
    @EnvironmentObject private var store: TankStore
    @State private var editing: Profile?
    @State private var removing: Profile?

    var body: some View {
        List {
            Section {
                ForEach(store.data.profiles) { item in
                    let title = store.data.displayTitle(for: item)
                    HStack {
                        Button {
                            store.select(item.id)
                        } label: {
                            HStack {
                                Image(systemName: item.id == store.profile.id ? "checkmark.circle.fill" : "circle")
                                Text(title).foregroundStyle(Color.abyss)
                                    .fontWeight(item.id == store.profile.id ? .semibold : .regular)
                                Spacer()
                            }.contentShape(Rectangle()).frame(minHeight: 44)
                        }.buttonStyle(.borderless)
                            .accessibilityAddTraits(item.id == store.profile.id ? .isSelected : [])
                        Button {
                            if !store.pro && item.id != TankData.ownerID { store.showPaywall = true }
                            else { editing = item }
                        } label: {
                            Image(systemName: "pencil").frame(width: 44, height: 44)
                        }.buttonStyle(.borderless).accessibilityLabel(L("编辑档案") + " · " + title)
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        if store.pro && item.id != TankData.ownerID {
                            Button(role: .destructive) { removing = item } label: {
                                Label(L("删除"), systemImage: "trash")
                            }
                        }
                    }
                }
                Button {
                    if store.pro { editing = Profile(name: "") }
                    else { store.showPaywall = true }
                } label: {
                    Label(L("添加档案"), systemImage: "person.badge.plus")
                }.disabled(store.data.profiles.count >= 5)
            } footer: {
                Text(L("除本人外可添加 4 个档案。每人的记录、日常和图鉴单独保存。")).foregroundStyle(Color.abyss)
            }
            .listRowBackground(Color.foam)
        }
        .tankPage().navigationTitle(L("管理档案")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { item in
            ProfileEditor(profile: item).presentationDetents([.medium, .large])
        }
        .alert(L("删除档案及全部记录？"), isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { item in
            Button(L("删除"), role: .destructive) { remove(item.id) }
            Button(L("取消"), role: .cancel) {}
        } message: { item in Text(store.data.displayTitle(for: item)) }
    }

    private func remove(_ id: UUID) {
        guard store.pro, id != TankData.ownerID else { return }
        store.update { $0.removeProfile(id) }
    }
}

private struct ProfileEditor: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.dismiss) private var dismiss
    @State var profile: Profile
    @State private var failed = false

    private var name: String { profile.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var exists: Bool { store.data.profiles.contains { $0.id == profile.id } }
    private var duplicate: Bool { store.data.nameIsTaken(name, for: profile.id) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("昵称"), text: $profile.name).foregroundStyle(Color.abyss)
                    if duplicate { Text(L("请使用不同的昵称。")).foregroundStyle(Color.coral) }
                    if failed { Text(L("未能保存，请重试。")).foregroundStyle(Color.coral) }
                }
                .listRowBackground(Color.foam)
            }
            .tankPage()
            .navigationTitle(exists ? L("编辑档案") : L("添加档案"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) { commit() }
                        .disabled(name.isEmpty || name.count > 64 || duplicate)
                }
            }
        }
    }

    private func commit() {
        let item = Profile(id: profile.id, name: name)
        let allowed = store.pro || profile.id == TankData.ownerID
        guard allowed else { failed = true; return }
        let ok = store.update { data in
            guard !data.nameIsTaken(item.name, for: item.id) else { throw TankStorageError.invalid }
            if let i = data.profiles.firstIndex(where: { $0.id == item.id }) {
                data.profiles[i] = item
            } else {
                guard data.profiles.count < 5 else { throw TankStorageError.invalid }
                data.profiles.append(item)
                data.selectedID = item.id
            }
        }
        if ok { dismiss() } else { failed = true }
    }
}
