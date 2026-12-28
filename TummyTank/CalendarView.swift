import SwiftUI

struct CalendarView: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var jump = false

    private var calendar: Calendar { store.calendar }
    private var today: CivilDay { CivilDay(store.now, calendar) }
    private var selected: CivilDay { store.calendarSelection ?? today }
    private var date: Date { selected.date(in: calendar) }
    private var month: Date { calendar.dateInterval(of: .month, for: date)?.start ?? date }

    var body: some View {
        let entries = Array(store.entries.reversed())
        let grouped = Dictionary(grouping: entries.filter { $0.date <= store.now }) { CivilDay($0.date, calendar) }
        let logs = grouped[selected] ?? []
        let future = entries.filter { $0.date > store.now }
        let metrics = TankMetrics.evaluate(entries, now: store.now, calendar: calendar, pro: store.pro)
        ScrollView {
            LazyVStack(spacing: 14) {
                monthGrid(grouped)
                dayHeader(count: logs.count)
                if logs.isEmpty {
                    HStack(spacing: 12) {
                        CreatureView(species: 0).frame(width: 58, height: 46).accessibilityHidden(true)
                        Text(L("这天还没有记录")).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .tankCard()
                }
                ForEach(Array(logs.enumerated()), id: \.element.id) { offset, entry in
                    historyRow(entry, number: offset + 1, species: metrics.creatures[entry.id] ?? 0)
                }
                if selected <= today { DailyView(day: selected) }
                ForEach(future) { entry in
                    Button {
                        store.openLog(entry, isNew: false, fromCalendar: true)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(L("记录时间晚于现在，轻点纠正。"), systemImage: "clock.badge.exclamationmark")
                                .font(.subheadline.bold()).foregroundStyle(Color.ocean)
                            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline.monospacedDigit())
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tankCard()
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 760).padding(16).frame(maxWidth: .infinity)
        }
        .tankPage()
        .navigationTitle(L("月历"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("今天")) { store.calendarSelection = nil }
            }
        }
        .sheet(isPresented: $jump) {
            NavigationStack {
                DatePicker(L("选择日期"), selection: Binding(
                    get: { min(date, store.now) }, set: { store.calendarSelection = CivilDay($0, calendar) }),
                           in: ...store.now, displayedComponents: .date)
                    .datePickerStyle(.graphical).padding(6)
                    .background(PaperSurface(radius: 22))
                    .frame(maxWidth: 500).padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .tankPage()
                    .navigationTitle(L("选择日期")).navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { jump = false } }
                    }
            }
            .environment(\.calendar, calendar)
            .presentationDetents([.large])
        }
    }

    private func monthGrid(_ grouped: [CivilDay: [Entry]]) -> some View {
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        let offset = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2), count: 7)
        return VStack(spacing: 12) {
            HStack(spacing: 0) {
                arrow(-1)
                Spacer()
                Button { jump = true } label: {
                    HStack(spacing: 5) {
                        Text(month.formatted(.dateTime.year().month(.wide)))
                            .lineLimit(1).minimumScaleFactor(0.65)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .font(.system(.title2, design: .rounded, weight: .heavy)).frame(minHeight: 44)
                }
                .foregroundStyle(Color.abyss)
                .accessibilityIdentifier("calendar.ready")
                Spacer()
                arrow(1).disabled(calendar.compare(date, to: store.now, toGranularity: .month) != .orderedAscending)
            }
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(-7..<0, id: \.self) { index in
                    let n = (calendar.firstWeekday + 6 + index) % 7
                    Text(calendar.veryShortStandaloneWeekdaySymbols[n])
                        .font(.caption.bold()).foregroundStyle(Color.ocean).accessibilityHidden(true)
                }
                ForEach(0..<(count + offset), id: \.self) { index in
                    if index < offset {
                        Color.clear.frame(height: 1).accessibilityHidden(true)
                    } else if let day = calendar.date(byAdding: .day, value: index - offset, to: month) {
                        cell(day, logs: grouped[CivilDay(day, calendar)] ?? [])
                    }
                }
            }
        }
        .tankCard()
    }

    private func arrow(_ direction: Int) -> some View {
        Button {
            guard let value = calendar.date(byAdding: .month, value: direction, to: date) else { return }
            store.calendarSelection = min(CivilDay(value, calendar), today)
        } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.headline).frame(width: 34, height: 34)
                .background(Color.ocean.opacity(0.08), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(direction < 0 ? L("上个月") : L("下个月"))
    }

    private func cell(_ day: Date, logs: [Entry]) -> some View {
        let key = CivilDay(day, calendar)
        let active = key == selected
        let future = key > today
        let colorIDs = Array(Set(logs.map(\.color))).sorted().prefix(3)
        let background = active ? Color.currentBlue : (logs.isEmpty ? Color.clear : Color.ocean.opacity(0.09))
        return Button {
            store.calendarSelection = key
        } label: {
            VStack(spacing: 3) {
                Text(String(calendar.component(.day, from: day)))
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                HStack(spacing: 2) {
                    ForEach(colorIDs, id: \.self) { id in
                        Circle().fill(LogKey.swatches[id]).frame(width: 5, height: 5)
                            .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 0.5))
                    }
                    if !logs.isEmpty {
                        Text(String(logs.count)).font(.caption2.bold()).monospacedDigit()
                    }
                }
                .frame(minHeight: 13)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 45)
            .foregroundStyle(active ? Color.white : (future ? Color.secondary : Color.abyss))
            .background(background, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                if key == today && !active {
                    RoundedRectangle(cornerRadius: 12).stroke(Color.ocean, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(F("记录 %d 次", logs.count))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func dayHeader(count: Int) -> some View {
        let stacked = textSize >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(date.formatted(.dateTime.weekday().month().day()))
                    .font(.headline).foregroundStyle(Color.abyss)
                Text(F("记录 %d 次", count)).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                let time = calendar.dateComponents([.hour, .minute], from: store.now)
                let when = calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: 0, of: date)
                let entry = Entry(profileID: store.profile.id, date: min(when ?? date, store.now))
                store.openLog(entry, isNew: false, fromCalendar: true)
            } label: {
                HStack(spacing: 6) {
                    Art.image("RecordIcon").resizable().scaledToFit()
                        .frame(width: 19, height: 19).accessibilityHidden(true)
                    Text(L("补记")).multilineTextAlignment(.center)
                }
            }
            .buttonStyle(OceanButton())
            .fixedSize(horizontal: !stacked, vertical: false)
            .accessibilityIdentifier("calendar.add")
            .disabled(selected > today)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(PaperSurface(radius: 20))
    }

    private func historyRow(_ entry: Entry, number: Int, species: Int) -> some View {
        Button {
            store.openLog(entry, isNew: false, fromCalendar: true)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                CreatureView(species: species)
                    .frame(width: 46, height: 46).padding(4)
                    .background(Color.ocean.opacity(0.08), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(entry.date.formatted(date: .omitted, time: .shortened))
                            .font(.headline.monospacedDigit())
                        Text(F("第 %d 次", number)).font(.caption.bold()).foregroundStyle(Color.ocean)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Circle().fill(LogKey.swatches[entry.color]).frame(width: 8, height: 8)
                        Text(entry.detailsConfirmed ? LogKey.form(entry.type) : L("详情未填")).font(.subheadline)
                    }
                    let detail = details(entry)
                    if !detail.isEmpty {
                        Text(detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    if !entry.note.isEmpty {
                        Text(entry.note).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .tankCard()
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("轻点编辑记录"))
    }

    private func details(_ entry: Entry) -> String {
        guard entry.detailsConfirmed else { return "" }
        var parts: [String] = []
        if entry.color > 0 { parts.append(LogKey.colors[entry.color]) }
        if entry.amount > 0 { parts.append(LogKey.amounts[entry.amount]) }
        if entry.minutes > 0 { parts.append(F("%d 分钟", entry.minutes)) }
        if entry.pain > 0 { parts.append(F("腹痛 %d/10", entry.pain)) }
        if entry.bloating { parts.append(L("胀气")) }
        if entry.medicine { parts.append(L("服药")) }
        return parts.joined(separator: " · ")
    }
}
