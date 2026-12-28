import SwiftUI

enum FoodTag {
    static let defaults = DayRecord.foodKeys

    static func title(_ value: String) -> String {
        switch value {
        case "veg": return L("蔬菜")
        case "dairy": return L("乳制品")
        case "spicy": return L("辛辣")
        case "coffee": return L("咖啡")
        case "alcohol": return L("酒精")
        case "eatingOut": return L("外食")
        default: return value.hasPrefix("tag:") ? String(value.dropFirst(4)) : value
        }
    }
}

private func cupCount(_ value: Int) -> String {
    value == 1 ? L("1 杯") : F("%d 杯", value)
}

enum DailySaveError: LocalizedError {
    case profileChanged, recordChanged

    var errorDescription: String? {
        switch self {
        case .profileChanged: return L("档案或访问权限已变化。请恢复权限后再试，或取消编辑。")
        case .recordChanged: return L("这天的日常已变更，请重新打开后编辑。")
        }
    }
}

final class DailyDraft: ObservableObject, Identifiable {
    enum SectionID: Hashable { case water, food, exercise, sleep }
    let id = UUID()
    let focus: SectionID
    private let initial: DayRecord
    private let wasPresent: Bool
    private let initialCustom: [String]
    @Published var draft: DayRecord
    @Published var custom: [String]
    @Published var input = ""

    init(profileID: UUID, day: CivilDay, data: TankData, focus: SectionID = .water) {
        self.focus = focus
        let existing = data.days.first { $0.profileID == profileID && $0.day == day }
        let record = existing ?? DayRecord(profileID: profileID, day: day)
        let tags = data.customFoods[profileID] ?? []
        initial = record
        wasPresent = existing != nil
        initialCustom = tags
        draft = record
        custom = tags
    }

    func commit(into data: inout TankData, pro: Bool) throws {
        let profileID = initial.profileID
        guard data.activeProfile(pro: pro).id == profileID, draft.profileID == profileID else {
            throw DailySaveError.profileChanged
        }
        let index = data.days.firstIndex { $0.profileID == profileID && $0.day == initial.day }
        let current = index.map { data.days[$0] }
        guard draft.id == initial.id, draft.day == initial.day,
              current == (wasPresent ? initial : nil),
              (data.customFoods[profileID] ?? []) == initialCustom else {
            throw DailySaveError.recordChanged
        }
        data.customFoods[profileID] = custom.isEmpty ? nil : custom
        let hasValues = draft.water > 0 || !draft.foods.isEmpty || draft.exercise > 0 || draft.sleep > 0
        if let index {
            if hasValues { data.days[index] = draft }
            else { data.days.remove(at: index) }
        } else if hasValues {
            data.days.append(draft)
        }
    }
}

struct DailyView: View {
    let day: CivilDay
    var bubbleSize: CGFloat = 50
    @EnvironmentObject private var store: TankStore
    @Environment(\.dynamicTypeSize) private var size

    private var daily: DayRecord {
        store.days.first { $0.day == day } ?? DayRecord(profileID: store.profile.id, day: day)
    }

    var body: some View {
        let record = daily
        let wide = size.isAccessibilitySize
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 4), count: wide ? 2 : 4)
        let showValues = record.water > 0 || !record.foods.isEmpty || record.exercise > 0 || record.sleep > 0
        LazyVGrid(columns: columns, spacing: 14) {
            Button {
                addWater(to: record)
            } label: {
                metric("HabitWater", L("喝水"), showValues ? cupCount(record.water) : nil)
            }
            .disabled(record.water >= 9999)
            .accessibilityLabel(L("加一杯水"))
            .accessibilityValue(cupCount(record.water))
            .accessibilityIdentifier("daily.water")

            Button { edit(record, focus: .food) } label: {
                metric("HabitFood", L("饮食"), showValues ? String(record.foods.count) : nil)
            }
            .accessibilityLabel(L("饮食") + " · " + L("编辑日常"))
            .accessibilityValue(record.foods.map(FoodTag.title).joined(separator: " · "))
            .accessibilityIdentifier("daily.edit")

            Button { edit(record, focus: .exercise) } label: {
                metric("HabitMove", L("运动"), showValues ? F("%d 分钟", record.exercise) : nil)
            }
            Button { edit(record, focus: .sleep) } label: {
                metric("HabitSleep", L("睡眠"), showValues ? F("%@ 小时", record.sleep.formatted()) : nil)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 15).padding(.vertical, 13)
        .background { PaperSurface(radius: 17) }
        .sensoryFeedback(.increase, trigger: record.water)
    }

    private func edit(_ record: DayRecord, focus: DailyDraft.SectionID) {
        store.openDaily(DailyDraft(profileID: record.profileID, day: record.day, data: store.data, focus: focus))
    }

    private func metric(_ art: String, _ title: String, _ value: String?) -> some View {
        VStack(spacing: 3) {
            Art.image(art).resizable().scaledToFit()
                .frame(width: bubbleSize, height: bubbleSize)
                .shadow(color: Color.abyss.opacity(0.19), radius: 2.5, x: 1, y: 3)
                .accessibilityHidden(true)
                .padding(.bottom, 4)
            Text(title).font(.subheadline.bold()).foregroundStyle(Color.abyss)
                .lineLimit(1).minimumScaleFactor(0.65)
            if let value {
                Text(value).font(.caption2.weight(.medium)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.64).foregroundStyle(Color.blueInk)
                    .contentTransition(.numericText())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }

    private func addWater(to day: DayRecord) {
        store.update { data in
            guard data.activeProfile(pro: store.pro).id == day.profileID else {
                throw DailySaveError.profileChanged
            }
            if let i = data.days.firstIndex(where: {
                $0.profileID == day.profileID && $0.day == day.day
            }) {
                data.days[i].water = min(9999, data.days[i].water + 1)
            } else {
                data.days.append(DayRecord(profileID: day.profileID, day: day.day, water: 1))
            }
        }
    }
}

struct DailyEditor: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var session: DailyDraft
    @State private var failure: String?
    @State private var retiring: String?
    @Environment(\.dynamicTypeSize) private var size

    private var choices: [String] {
        let tags = FoodTag.defaults + session.custom
        return tags + session.draft.foods.filter { !tags.contains($0) }
    }

    private var newName: String { session.input.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var duplicate: Bool {
        choices.contains { FoodTag.title($0).localizedCaseInsensitiveCompare(newName) == .orderedSame }
    }

    private var canAdd: Bool { !newName.isEmpty && newName.count <= 60 && !duplicate }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    fields
                }
                .onAppear {
                    if session.focus != .water {
                        proxy.scrollTo(session.focus, anchor: .center)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .tankPage()
            .navigationTitle(L("编辑日常"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成"), action: save).disabled(!newName.isEmpty && !canAdd)
                }
            }
            .alert(failure ?? "", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) {
                Button(L("好"), role: .cancel) {}
            }
            .confirmationDialog(L("从列表移除标签？已有日常记录会保留。"), isPresented: Binding(
                get: { retiring != nil }, set: { if !$0 { retiring = nil } }
            ), titleVisibility: .visible, presenting: retiring) { tag in
                Button(L("移除标签"), role: .destructive) { session.custom.removeAll { $0 == tag } }
                Button(L("取消"), role: .cancel) {}
            }
        }
        .tint(Color.ocean)
    }

    private func title(_ art: String, _ label: String) -> some View {
        HStack(spacing: 9) {
            Art.image(art).resizable().scaledToFit().frame(width: 31, height: 31)
                .accessibilityHidden(true)
            Text(label).foregroundStyle(Color.abyss)
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            if session.draft.profileID != store.profile.id {
                DraftProfile(id: session.draft.profileID)
            }
            Text(session.draft.day.date(in: store.calendar).formatted(date: .complete, time: .omitted))
                .font(.headline)
            VStack(spacing: 14) {
                Stepper(value: $session.draft.water, in: 0...9999) {
                    title("HabitWater", L("喝水") + " · " + cupCount(session.draft.water))
                }
                Divider()
                Stepper(value: $session.draft.exercise, in: 0...1440, step: 5) {
                    title("HabitMove", L("运动") + " · " + F("%d 分钟", session.draft.exercise))
                }.id(DailyDraft.SectionID.exercise)
                Divider()
                Stepper(value: $session.draft.sleep, in: 0...24, step: 0.5) {
                    title("HabitSleep", L("睡眠") + " · " + F("%@ 小时", session.draft.sleep.formatted()))
                }.id(DailyDraft.SectionID.sleep)
            }
            .tankCard()
            foodChoices.id(DailyDraft.SectionID.food)
        }
        .frame(maxWidth: 650).padding(16).frame(maxWidth: .infinity)
    }

    private var foodChoices: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("HabitFood", L("饮食标签")).font(.headline)
            let column = GridItem(.adaptive(minimum: size.isAccessibilitySize ? 145 : 85), spacing: 8)
            LazyVGrid(columns: [column], spacing: 9) {
                ForEach(choices, id: \.self) { tag in
                    tagButton(tag)
                }
            }
            HStack {
                TextField(L("自建标签"), text: $session.input)
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                    .onSubmit(addTag)
                Button(action: addTag) {
                    Image(systemName: "plus.circle.fill").font(.title2).frame(width: 44, height: 44)
                }
                .disabled(!canAdd).accessibilityLabel(L("添加标签"))
            }
            if !newName.isEmpty && !canAdd {
                Text(duplicate ? L("已有同名标签。") : L("标签最多 60 个字符。")).font(.footnote).foregroundStyle(.red)
            }
            if !session.custom.isEmpty {
                Menu {
                    ForEach(session.custom, id: \.self) { tag in
                        Button(FoodTag.title(tag), role: .destructive) { retiring = tag }
                    }
                } label: {
                    Label(L("移除标签"), systemImage: "minus.circle")
                }
            }
        }
        .tankCard()
    }

    private func tagButton(_ tag: String) -> some View {
        let active = session.draft.foods.contains(tag)
        return Button {
            if active { session.draft.foods.removeAll { $0 == tag } }
            else { session.draft.foods.append(tag) }
        } label: {
            Text(FoodTag.title(tag)).font(.subheadline.bold()).multilineTextAlignment(.center)
                .padding(7).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(active ? Color.white : Color.ocean)
                .background(active ? Color.currentBlue : Color.lagoon, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }

    private func addTag() {
        guard canAdd else { return }
        let value = "tag:" + newName
        session.custom.append(value)
        session.draft.foods.append(value)
        session.input = ""
    }

    private func save() {
        addTag()
        if store.update({ try session.commit(into: &$0, pro: store.pro) }) {
            dismiss()
        } else {
            failure = store.errorText ?? L("未能保存，请重试。")
            store.errorText = nil
        }
    }
}
