import SwiftUI
import Charts

private enum Period: Int, CaseIterable {
    case week, month, year

    var title: String {
        switch self {
        case .week: return L("近 7 天")
        case .month: return L("月")
        case .year: return L("年")
        }
    }

    var unit: Calendar.Component {
        switch self {
        case .week: return .day
        case .month: return .month
        case .year: return .year
        }
    }
}

struct StatsView: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.dynamicTypeSize) private var size
    @State private var selection: Period = .week
    @State private var offset = 0

    private var period: Period { store.pro ? selection : .week }
    private var cal: Calendar { store.calendar }

    private var range: (first: Date, last: Date) {
        let today = cal.startOfDay(for: store.now)
        if period == .week {
            let end = cal.date(byAdding: .day, value: store.pro ? 7 * offset : 0, to: today) ?? today
            return (cal.date(byAdding: .day, value: -6, to: end) ?? end, end)
        }
        let start = cal.dateInterval(of: period.unit, for: today)?.start ?? today
        let first = cal.date(byAdding: period.unit, value: offset, to: start) ?? start
        let next = cal.date(byAdding: period.unit, value: 1, to: first) ?? today
        let last = cal.date(byAdding: .day, value: -1, to: next) ?? today
        return (first, min(today, last))
    }

    var body: some View {
        let span = range
        let stats = TankStats.evaluate(store.entries, days: store.days, from: span.first,
                                       through: span.last, calendar: cal, now: store.now)
        ScrollView {
            VStack(spacing: 14) {
                periods
                overview(stats, first: span.first, last: span.last)
                if stats.total == 0 {
                    HStack {
                        CreatureView(species: 3).frame(width: 72, height: 58).accessibilityHidden(true)
                        Text(L("这段时间还没有记录")).font(.headline)
                        Spacer()
                    }
                    .tankCard()
                } else {
                    TypeDistribution(stats: stats)
                    times(stats)
                    gaps(stats)
                }
                foodCard(stats.foods)
                NavigationLink {
                    ReportView()
                } label: {
                    Label(L("生成就诊报告"), systemImage: "doc.text.image")
                }
                .buttonStyle(OceanButton())
            }
            .frame(maxWidth: 760).padding(16).frame(maxWidth: .infinity)
        }
        .tankPage()
        .navigationTitle(L("统计")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ReportView()
                } label: {
                    Label(L("报告"), systemImage: "doc.text")
                }
                .accessibilityIdentifier("stats.report")
            }
        }
        .onChange(of: store.pro) { _, pro in
            if !pro { offset = 0; selection = .week }
        }
    }

    private var periods: some View {
        HStack(spacing: 4) {
            ForEach(Period.allCases, id: \.self) { value in
                let active = value == period
                let locked = value != .week && !store.pro
                Button {
                    guard !locked else { store.showPaywall = true; return }
                    selection = value
                    offset = 0
                } label: {
                    HStack(spacing: 4) {
                        Text(value.title)
                        if locked { Image(systemName: "lock.fill").font(.caption) }
                    }
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(active ? Color.white : Color.ocean)
                    .background(active ? Color.currentBlue : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityValue(locked ? L("高级版") : "")
            }
        }
        .padding(5).background(PaperSurface(radius: 28))
    }

    private func overview(_ stats: TankStats, first: Date, last: Date) -> some View {
        let mean = stats.meanInterval?.formatted(.number.precision(.fractionLength(1))) ?? "—"
        let label = first.formatted(date: .abbreviated, time: .omitted)
            + " – " + last.formatted(date: .abbreviated, time: .omitted)
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 4))
        return VStack(spacing: 16) {
            HStack(spacing: 4) {
                Button {
                    if store.pro { offset -= 1 } else { store.showPaywall = true }
                } label: {
                    Image(systemName: store.pro ? "chevron.left" : "lock.fill").frame(width: 44, height: 44)
                }
                .accessibilityLabel(L("上一时段"))
                Text(label).font(.headline).foregroundStyle(Color.abyss)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("stats.ready")
                Button {
                    offset = min(0, offset + 1)
                } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }
                .accessibilityLabel(L("下一时段"))
                .disabled(offset >= 0)
            }
            layout {
                score(String(stats.total), L("总次数"), color: .ocean)
                score(String(stats.counts.filter { $0 > 0 }.count), L("记录天数"), color: .abyss)
                score(mean, L("平均间隔（天）"), color: .coral)
            }
            Divider()
            trend(stats)
        }
        .tankCard()
    }

    private func score(_ amount: String, _ title: String, color: Color) -> some View {
        VStack(spacing: 5) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(Color.blueInk)
                .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.75)
            Text(amount).font(.system(.title, design: .rounded, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.66).monospacedDigit().foregroundStyle(color)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title).accessibilityValue(amount)
    }

    private func trend(_ stats: TankStats) -> some View {
        var dates = stats.dates
        var values = stats.counts
        if period == .year {
            var sums: [Date: Int] = [:]
            for (day, count) in zip(dates, values) {
                let month = cal.dateInterval(of: .month, for: day)?.start ?? day
                sums[month, default: 0] += count
            }
            dates = sums.keys.sorted()
            values = dates.map { sums[$0] ?? 0 }
        }
        let labels = dates.map { date -> String in
            switch period {
            case .week: return date.formatted(.dateTime.weekday(.abbreviated))
            case .month: return date.formatted(.dateTime.month(.abbreviated).day())
            case .year: return date.formatted(.dateTime.month(.abbreviated))
            }
        }
        let title = period == .year ? L("每月次数") : L("每日次数")
        return CountBars(title: title, labels: labels, counts: values)
            .id(dates.first)
    }

    private func times(_ stats: TankStats) -> some View {
        let labels = ["00–04", "04–08", "08–12", "12–16", "16–20", "20–24"]
        let values = stride(from: 0, to: 24, by: 4).map { start in
            stats.hours[start..<(start + 4)].reduce(0, +)
        }
        return CountBars(title: L("常见时间段"), labels: labels, counts: values).tankCard()
    }

    private func gaps(_ stats: TankStats) -> some View {
        let labels = [L("1 天"), F("%d 天", 2), F("%d 天", 3), L("4 天及以上")]
        var values = [0, 0, 0, 0]
        for gap in stats.intervals where gap > 0 { values[min(4, gap) - 1] += 1 }
        return VStack(alignment: .leading, spacing: 8) {
            CountBars(title: L("间隔天数"), labels: labels, counts: values)
            Text(L("按相邻两个记录日的日期差计算。同一天内的多次记录只算一天。"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .tankCard()
    }

    private func foodCard(_ results: [FoodComparison]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Art.image("HabitFood").resizable().scaledToFit()
                    .frame(width: 38, height: 38).accessibilityHidden(true)
                Text(L("饮食与次日记录")).font(.headline).foregroundStyle(Color.abyss)
            }
            if results.isEmpty {
                Text(L("记下饮食标签，次日即可在这里对照。"))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(L("仅对照有饮食标签且次日也在范围内的日期。数字为次日平均记录次数，不表示因果关系。"))
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(results, id: \.tag) { result in
                    FoodBars(result: result)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tankCard()
    }
}

private struct CountBars: View {
    let title: String
    let labels: [String]
    let counts: [Int]
    @State private var selection: Int?

    var body: some View {
        let peak = counts.max() ?? 0
        let dense = counts.count > 7
        VStack(spacing: 12) {
            HStack {
                Text(title).font(.headline).foregroundStyle(Color.abyss)
                Spacer()
                if let index = selection, counts.indices.contains(index) {
                    Text(labels[index] + " · " + F("记录 %d 次", counts[index]))
                        .font(.caption.bold()).foregroundStyle(Color.ocean)
                } else {
                    Text(F("最高 %d 次", peak)).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .bottom, spacing: dense ? 3 : 7) {
                ForEach(counts.indices, id: \.self) { i in
                    let value = counts[i]
                    let selected = selection == i
                    let tint = selected || (selection == nil && value == peak) ? Color.coral : Color.currentBlue
                    Button {
                        selection = selected ? nil : i
                    } label: {
                        VStack(spacing: 7) {
                            if !dense {
                                Text(String(value)).font(.caption.bold()).foregroundStyle(Color.abyss)
                            }
                            Capsule().fill(Color.ocean.opacity(0.07))
                                .overlay(alignment: .bottom) {
                                    if value > 0 {
                                        Capsule().fill(tint.gradient)
                                            .frame(height: max(3, 73 * CGFloat(value) / CGFloat(max(1, peak))))
                                    }
                                }
                                .frame(maxWidth: 18)
                                .frame(height: 73)
                            if !dense {
                                Text(labels[i]).font(.caption2).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center).minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(labels[i])
                    .accessibilityValue(F("记录 %d 次", value))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if dense {
                HStack {
                    Text(labels[0])
                    Spacer()
                    Text(labels[labels.count / 2])
                    Spacer()
                    Text(labels[labels.count - 1])
                }
                .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }
}

private struct TypeDistribution: View {
    let stats: TankStats
    @Environment(\.dynamicTypeSize) private var size
    private let colors: [Color] = [
        Color(red: 0.40, green: 0.44, blue: 0.68), Color(red: 0.33, green: 0.58, blue: 0.74),
        Color(red: 0.21, green: 0.63, blue: 0.58), .currentBlue, .coral,
        Color(red: 0.88, green: 0.65, blue: 0.27), Color(red: 0.73, green: 0.40, blue: 0.46)
    ]

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(spacing: 22))
        VStack(alignment: .leading, spacing: 18) {
            Text(L("分型分布")).font(.headline).foregroundStyle(Color.abyss)
            if stats.unconfirmedCount > 0 {
                Text(F("详情未填 %d 次", stats.unconfirmedCount)).font(.subheadline).foregroundStyle(.secondary)
            }
            if stats.total > stats.unconfirmedCount { distribution(layout) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tankCard()
    }

    private func distribution(_ layout: AnyLayout) -> some View {
        layout {
            Chart {
                ForEach(stats.types.indices, id: \.self) { i in
                    if stats.types[i] > 0 {
                        SectorMark(angle: .value(L("总次数"), stats.types[i]),
                                   innerRadius: .ratio(0.68), angularInset: 1)
                            .foregroundStyle(colors[i])
                    }
                }
            }
            .frame(maxWidth: 174).aspectRatio(1, contentMode: .fit)
            .overlay {
                if let peak = stats.types.max(), peak > 0, let i = stats.types.firstIndex(of: peak) {
                    VStack(spacing: 3) {
                        Text(L("最常见")).font(.caption).foregroundStyle(.secondary)
                        Text(F("第 %d 型", i + 1)).font(.headline).foregroundStyle(Color.abyss)
                    }
                    .lineLimit(1).minimumScaleFactor(0.62)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 8) {
                ForEach(stats.types.indices, id: \.self) { i in
                    HStack(spacing: 6) {
                        Circle().fill(colors[i]).frame(width: 9, height: 9)
                        Text(F("第 %d 型", i + 1))
                        Spacer()
                        Text(String(stats.types[i])).bold().monospacedDigit()
                    }
                    .font(.subheadline).accessibilityElement(children: .combine)
                }
            }
            .frame(minWidth: 95, maxWidth: .infinity)
        }
    }
}

private struct FoodBars: View {
    let result: FoodComparison

    var body: some View {
        let yes = Double(result.withCount) / Double(max(1, result.withDays))
        let no = Double(result.withoutCount) / Double(max(1, result.withoutDays))
        let peak = max(yes, no, 0.01)
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text(FoodTag.title(result.tag)).font(.subheadline.bold())
            bar(L("有此标签"), days: result.withDays, average: yes, peak: peak, color: .currentBlue)
            bar(L("无此标签"), days: result.withoutDays, average: no, peak: peak, color: .coral)
        }
    }

    private func bar(_ title: String, days: Int, average: Double, peak: Double, color: Color) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(title + " · " + (days == 1 ? L("1 天") : F("%d 天", days)))
                Spacer()
                Text(days == 0 ? "—" : average.formatted(.number.precision(.fractionLength(2))))
                    .fontWeight(.bold).monospacedDigit()
            }
            .font(.caption)
            GeometryReader { proxy in
                Capsule().fill(Color.ocean.opacity(0.08))
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: proxy.size.width * CGFloat(average / peak))
                    }
            }
            .frame(height: 7)
        }
        .accessibilityElement(children: .combine)
    }
}
