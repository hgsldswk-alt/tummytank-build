import SwiftUI

enum LogKey {
    static var forms: [String] {
        [L("分散硬粒"), L("成串硬块"), L("表面开裂"), L("柔软光滑"), L("松软小块"), L("糊状"), L("水样")]
    }

    static var colors: [String] {
        [L("未选"), L("棕色"), L("黄色"), L("绿色"), L("红色"), L("黑色"), L("灰白色")]
    }

    static var amounts: [String] {
        [L("未选"), L("少量"), L("中等量"), L("较多")]
    }

    static let swatches: [Color] = [
        .ocean, Color(red: 0.57, green: 0.34, blue: 0.21),
        Color(red: 0.95, green: 0.72, blue: 0.21), Color(red: 0.26, green: 0.60, blue: 0.46),
        Color(red: 0.83, green: 0.23, blue: 0.26), Color(white: 0.14), Color(white: 0.84)
    ]

    static func form(_ type: Int) -> String {
        F("第 %d 型", type) + " · " + forms[type - 1]
    }
}

final class LogDraft: ObservableObject {
    let entry: Entry
    let isNew: Bool
    let fromCalendar: Bool
    let inHistory: Bool
    @Published var draft: Entry

    init(entry: Entry, isNew: Bool, fromCalendar: Bool, inHistory: Bool) {
        self.entry = entry
        self.isNew = isNew
        self.fromCalendar = fromCalendar
        self.inHistory = inHistory
        draft = entry
    }

    var confirmedEntry: Entry {
        var confirmed = draft
        confirmed.detailsConfirmed = true
        return confirmed
    }
}

struct LogEditor: View {
    @ObservedObject var session: LogDraft
    @EnvironmentObject private var store: TankStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var confirmDelete = false
    @State private var failure: String?
    @State private var discard = false

    private var entry: Entry { session.entry }
    private var isNew: Bool { session.isNew }
    private var draft: Entry {
        get { session.draft }
        nonmutating set { session.draft = newValue }
    }
    private var inHistory: Bool { session.inHistory }
    private var edited: Bool { draft != entry }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    timeCard
                    shapeCard
                    colorCard
                    symptoms
                    notes
                    if inHistory && !isNew {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label(L("删除这条记录"), systemImage: "trash").padding(.vertical, 12)
                        }
                        .confirmationDialog(L("删除后无法恢复这条记录。"),
                                            isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button(L("确认删除"), role: .destructive, action: remove)
                            Button(L("取消"), role: .cancel) {}
                        }
                    }
                }
                .frame(maxWidth: 650).padding(16).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .tankPage()
            .navigationTitle(isNew ? L("补充细节") : (inHistory ? L("编辑记录") : L("补记")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isNew ? L("撤销") : L("取消")) {
                        if isNew { remove() }
                        else if edited { discard = true }
                        else { dismiss() }
                    }
                    .accessibilityIdentifier(isNew ? "log.undo" : "log.cancel")
                    .confirmationDialog(L("放弃这次更改？"), isPresented: $discard, titleVisibility: .visible) {
                        Button(L("放弃更改"), role: .destructive) { dismiss() }
                        Button(L("继续编辑"), role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成"), action: commit)
                        .disabled(draft.note.count > 4000)
                        .accessibilityIdentifier("log.done")
                }
            }
            .alert(L("提示"), isPresented: Binding(get: { failure != nil },
                                                set: { if !$0 { failure = nil } })) {
                if isNew {
                    Button(L("放弃补充，保留已记的一次"), role: .destructive) { dismiss() }
                }
                Button(L("继续编辑"), role: .cancel) {}
            } message: { Text(failure ?? "") }
        }
        .interactiveDismissDisabled(edited)
        .tint(Color.ocean)
    }

    private func remove() {
        guard store.delete(entry) else {
            failure = isNew ? L("撤销未成功，已记的一次仍保留。") : (store.errorText ?? L("未能保存，请重试。"))
            store.errorText = nil
            return
        }
        dismiss()
    }

    private func commit() {
        guard !inHistory || edited || !entry.detailsConfirmed else { dismiss(); return }
        let confirmed = session.confirmedEntry
        guard store.save(confirmed, replacing: inHistory ? entry : nil) else {
            failure = store.errorText ?? L("未能保存，请重试。")
            store.errorText = nil
            return
        }
        if session.fromCalendar { store.calendarSelection = CivilDay(confirmed.date, store.calendar) }
        dismiss()
    }

    private var timeCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            DraftProfile(id: entry.profileID)
            if isNew {
                HStack(spacing: 9) {
                    Art.image("RecordIcon").resizable().scaledToFit()
                        .frame(width: 19, height: 19).padding(6)
                        .background(Color.recordFill, in: Circle()).accessibilityHidden(true)
                    Text(L("已记录，可随时再补充")).font(.subheadline.bold())
                        .foregroundStyle(Color.abyss).accessibilityIdentifier("log.ready")
                }
                Divider()
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    Label(L("时间"), systemImage: "clock").font(.headline).fixedSize()
                    Spacer(minLength: 4)
                    dateControl([.date, .hourAndMinute]).fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label(L("时间"), systemImage: "clock").font(.headline)
                    dateControl([.date, .hourAndMinute])
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label(L("时间"), systemImage: "clock").font(.headline)
                    dateControl(.date)
                    dateControl(.hourAndMinute)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tankCard()
    }

    private func dateControl(_ components: DatePickerComponents) -> some View {
        DatePicker(L("记录时间"), selection: $session.draft.date, in: ...max(entry.date, store.now),
                   displayedComponents: components)
            .labelsHidden()
    }

    private var shapeCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(L("布里斯托分型")).font(.headline).foregroundStyle(Color.abyss)
            let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 5),
                                count: size.isAccessibilitySize ? 4 : 7)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(1...7, id: \.self) { value in
                    formOption(value)
                }
            }
            Text(LogKey.form(draft.type)).font(.subheadline.bold()).foregroundStyle(Color.ocean)
                .frame(maxWidth: .infinity)
        }
        .tankCard()
        .sensoryFeedback(.selection, trigger: draft.type)
    }

    private func formOption(_ value: Int) -> some View {
        let active = draft.type == value
        return Button {
            draft.type = value
        } label: {
            VStack(spacing: 5) {
                Art.image("Type\(value)").resizable().scaledToFit()
                    .frame(maxWidth: 32).frame(height: 30)
                    .padding(3).background(Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(String(value)).font(.system(.subheadline, design: .rounded, weight: .bold))
                    .monospacedDigit()
            }
            .padding(3).padding(.bottom, 3).frame(maxWidth: .infinity)
            .foregroundStyle(active ? Color.white : Color.ocean)
            .background(active ? Color.currentBlue : Color.ocean.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                if active { RoundedRectangle(cornerRadius: 13).strokeBorder(Color.ocean, lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(LogKey.form(value))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var colorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L("颜色"), systemImage: "paintpalette").font(.headline)
                Spacer()
                Text(LogKey.colors[draft.color]).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                ForEach(0...6, id: \.self) { index in
                    colorOption(index)
                }
            }
            Divider()
            Text(L("量")).font(.headline)
            if size.isAccessibilitySize {
                amountMenu.pickerStyle(.menu)
            } else {
                amountMenu.pickerStyle(.segmented)
            }
        }
        .tankCard()
        .sensoryFeedback(.selection, trigger: draft.color)
    }

    private func colorOption(_ index: Int) -> some View {
        let selected = draft.color == index
        return Button {
            draft.color = index
        } label: {
            ZStack {
                if index == 0 {
                    Image(systemName: "nosign").font(.title3).foregroundStyle(.secondary)
                } else {
                    Circle().fill(LogKey.swatches[index]).padding(5)
                        .overlay(Circle().stroke(.secondary.opacity(0.3)).padding(5))
                }
                if selected {
                    Circle().stroke(Color.ocean, lineWidth: 2.5)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 40, maxHeight: 40)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(LogKey.colors[index])
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var amountMenu: some View {
        Picker(L("量"), selection: $session.draft.amount) {
            ForEach(0...3, id: \.self) { index in Text(LogKey.amounts[index]).tag(index) }
        }
        .labelsHidden()
    }

    private var symptoms: some View {
        VStack(alignment: .leading, spacing: 12) {
            Stepper(value: $session.draft.minutes, in: 0...1440) {
                Label(L("用时") + " · " + (draft.minutes > 0 ? F("%d 分钟", draft.minutes) : L("未选")),
                      systemImage: "timer")
            }
            Divider()
            HStack {
                Label(L("腹痛程度"), systemImage: "waveform.path.ecg")
                Spacer()
                Text(draft.pain == 0 ? L("无痛") : String(draft.pain) + " / 10")
                    .monospacedDigit().foregroundStyle(Color.coral)
            }
            Slider(value: Binding(get: { Double(draft.pain) }, set: { draft.pain = Int($0.rounded()) }),
                   in: 0...10, step: 1) { Text(L("腹痛程度")) }
            Divider()
            Toggle(isOn: $session.draft.bloating) { Label(L("胀气"), systemImage: "wind") }
            Toggle(isOn: $session.draft.medicine) { Label(L("服药"), systemImage: "pills") }
        }
        .tankCard()
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L("备注"), systemImage: "text.alignleft").font(.headline)
            TextField(L("想补充的细节"), text: $session.draft.note, axis: .vertical)
                .lineLimit(3...12)
                .padding(12)
                .background(Color.lagoon, in: RoundedRectangle(cornerRadius: 12))
                .autocorrectionDisabled()
            if draft.note.count > 4000 {
                Text(L("备注最多 4000 个字符。")).foregroundStyle(.red).font(.footnote)
            }
        }
        .tankCard()
    }
}
