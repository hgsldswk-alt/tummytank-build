import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum ReportRange {
    static let limit = 366
    case recent(Int)
    case manual(CivilDay, CivilDay)

    func bounds(today: CivilDay) -> (start: CivilDay, end: CivilDay) {
        switch self {
        case .recent(let days): return (today.adding(days: 1 - days), today)
        case .manual(let first, let last): return (first, last)
        }
    }

    func settingStart(_ day: CivilDay, today: CivilDay) -> Self {
        let last = min(max(day, bounds(today: today).end), day.adding(days: Self.limit - 1))
        return .manual(day, last)
    }

    func settingEnd(_ day: CivilDay, today: CivilDay) -> Self {
        let first = max(min(day, bounds(today: today).start), day.adding(days: 1 - Self.limit))
        return .manual(first, day)
    }
}

struct ReportView: View {
    @EnvironmentObject private var store: TankStore
    @State private var range = ReportRange.recent(30)
    @State private var picture: UIImage?
    @State private var sharing = false
    @State private var document: ReportPDF?
    @State private var exporting = false
    @State private var failed = false
    @State private var enlarging = false
    @State private var zoom = 2.0

    private var cal: Calendar { store.calendar }
    private var today: CivilDay { CivilDay(store.now, cal) }
    private var start: Date { range.bounds(today: today).start.date(in: cal) }
    private var end: Date { range.bounds(today: today).end.date(in: cal) }

    private var firstDate: Binding<Date> {
        Binding(get: { start }, set: { date in
            range = range.settingStart(CivilDay(date, cal), today: today)
        })
    }

    private var lastDate: Binding<Date> {
        Binding(get: { end }, set: { date in
            range = range.settingEnd(CivilDay(date, cal), today: today)
        })
    }

    var body: some View {
        let stats = TankStats.evaluate(store.entries, days: [], from: start, through: end,
                                       calendar: cal, now: store.now)
        let page = ReportPage(name: store.data.displayTitle(for: store.profile), dates: dateRange,
                              stats: stats, calendar: cal)
        ScrollView {
            VStack(spacing: 18) {
                controls
                preview(page)
                actions(page)
                Text(L("报告含个人记录，分享前请确认接收人。"))
                    .font(.footnote).foregroundStyle(Color.abyss).multilineTextAlignment(.center)
            }
            .frame(maxWidth: 550).padding(16).frame(maxWidth: .infinity)
        }
        .tankPage()
        .navigationTitle(L("就诊报告"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $sharing, onDismiss: { picture = nil }) {
            if let picture { ShareSheet(items: [picture]) }
        }
        .sheet(isPresented: $enlarging) { detail(page) }
        .fileExporter(isPresented: $exporting, document: document, contentType: .pdf,
                      defaultFilename: "TummyTank-" + Day.key(end, cal)) { result in
            document = nil
            if case .failure = result { failed = true }
        }
        .alert(L("导出失败，请重试。"), isPresented: $failed) {
            Button(L("好"), role: .cancel) {}
        }
    }

    private var dateRange: String {
        start.formatted(date: .abbreviated, time: .omitted) + " – " + end.formatted(date: .abbreviated, time: .omitted)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("报告日期范围")).font(.headline).foregroundStyle(Color.abyss)
                    .accessibilityIdentifier("report.ready")
                Spacer()
                Menu {
                    ForEach([7, 14, 31, 90, 366], id: \.self) { count in
                        Button {
                            range = .recent(count)
                        } label: {
                            Label(F("最近 %d 天", count), systemImage: "calendar")
                        }
                    }
                } label: {
                    Label(L("快速选择"), systemImage: "calendar").font(.subheadline.bold())
                        .frame(minHeight: 44)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    DatePicker(L("起始日期"), selection: firstDate, in: ...max(start, store.now), displayedComponents: .date)
                        .labelsHidden()
                    Text("–").foregroundStyle(.secondary)
                    DatePicker(L("结束日期"), selection: lastDate, in: ...max(end, store.now), displayedComponents: .date)
                        .labelsHidden()
                }.fixedSize(horizontal: true, vertical: false)
                VStack(spacing: 12) {
                    DatePicker(L("起始日期"), selection: firstDate, in: ...max(start, store.now), displayedComponents: .date)
                    DatePicker(L("结束日期"), selection: lastDate, in: ...max(end, store.now), displayedComponents: .date)
                }
            }
            .environment(\.timeZone, cal.timeZone)
            .frame(maxWidth: .infinity)
            Text(F("每页最多 %d 天。轻点报告可放大。", ReportRange.limit))
                .font(.caption).foregroundStyle(.secondary)
        }
        .tankCard()
    }

    private func preview(_ page: ReportPage) -> some View {
        GeometryReader { proxy in
            page.scaleEffect(proxy.size.width / ReportPage.width, anchor: .topLeading)
        }
        .aspectRatio(ReportPage.width / ReportPage.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.16), radius: 8, y: 5)
        .contentShape(Rectangle())
        .onTapGesture { enlarging = true }
        .accessibilityAction(named: Text(L("放大报告"))) { enlarging = true }
        .accessibilityIdentifier("report.preview")
    }

    private func detail(_ page: ReportPage) -> some View {
        let scale = CGFloat(zoom)
        return NavigationStack {
            VStack {
                ScrollView([.horizontal, .vertical]) {
                    page.scaleEffect(scale, anchor: .topLeading)
                        .frame(width: ReportPage.width * scale, height: ReportPage.height * scale, alignment: .topLeading)
                }
                HStack {
                    Image(systemName: "minus.magnifyingglass")
                    Slider(value: $zoom, in: 0.6...3.5) { Text(L("缩放")) }
                    Image(systemName: "plus.magnifyingglass")
                }
                .padding().foregroundStyle(Color.abyss)
                .background(PaperSurface(radius: 20)).padding(.horizontal, 12)
            }
            .tankPage().navigationTitle(L("就诊报告")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { enlarging = false } }
            }
        }
    }

    private func actions(_ page: ReportPage) -> some View {
        VStack(spacing: 12) {
            Button {
                guard let image = page.render() else { failed = true; return }
                picture = image
                sharing = true
            } label: {
                Label(L("分享报告图"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(OceanButton())
            Button {
                guard store.pro else { store.showPaywall = true; return }
                guard let data = page.pdf() else { failed = true; return }
                document = ReportPDF(data: data)
                exporting = true
            } label: {
                Label(L("导出 PDF"), systemImage: store.pro ? "doc.richtext" : "lock.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain).foregroundStyle(Color.ocean)
            .padding(.vertical, 4)
            .background(PaperSurface(radius: 24))
        }
    }
}

private struct ReportPDF: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let value = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = value
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ReportPage: View {
    static let width: CGFloat = 480
    static let height: CGFloat = 679
    let name: String
    let dates: String
    let stats: TankStats
    let calendar: Calendar
    private let ink = Color(red: 0.10, green: 0.23, blue: 0.36)
    private let sea = Color(red: 0.18, green: 0.36, blue: 0.54)
    private let accent = Color(red: 0.85, green: 0.34, blue: 0.26)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("就诊报告")).font(.system(size: 24, weight: .heavy, design: .rounded))
                    Text(dates).font(.system(size: 14, weight: .medium))
                }
                .layoutPriority(1)
                Spacer(minLength: 10)
                Text(name).font(.system(size: 16, weight: .semibold)).frame(maxWidth: 155, alignment: .trailing)
            }
            .foregroundStyle(.white).padding(.horizontal, 24)
            .frame(width: Self.width, height: 85)
            .background(LinearGradient(colors: [ink, sea], startPoint: .leading, endPoint: .trailing))
            HStack(spacing: 6) {
                metric(stats.total, L("总次数"))
                metric(stats.counts.filter { $0 > 0 }.count, L("记录天数"))
                metric(stats.painCount, L("伴腹痛次数"))
                metric(stats.medicineCount, L("标记服药的记录数"))
            }
            .padding(.horizontal, 20).frame(height: 84)
            Divider()
            section(L("每日次数"))
            if stats.dates.count <= 31 {
                calendarCells
            } else if stats.dates.count <= 91 {
                compactCells
            } else {
                yearMatrix
            }
            Spacer(minLength: 0)
            section(L("分型分布"), note: F("详情未填 %d 次", stats.unconfirmedCount))
            forms
            Spacer(minLength: 0)
            Text(L("记录工具，不是医疗器械；身体不适请看医生"))
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 42)
                .padding(.horizontal, 18)
                .background(sea.opacity(0.06))
        }
        .lineLimit(1).minimumScaleFactor(0.62)
        .frame(width: Self.width, height: Self.height)
        .foregroundStyle(ink).background(Color.white)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    private func section(_ label: String, note: String? = nil) -> some View {
        HStack {
            Capsule().fill(accent).frame(width: 5, height: 16)
            Text(label).font(.system(size: 17, weight: .bold))
            if let note {
                Spacer(minLength: 8)
                Text(note).font(.system(size: 13, weight: .medium)).foregroundStyle(sea)
            }
        }
        .frame(height: 44).padding(.horizontal, 24)
    }

    private func metric(_ value: Int, _ title: String) -> some View {
        VStack(spacing: 5) {
            Text(String(value)).font(.system(size: 24, weight: .heavy, design: .rounded)).foregroundStyle(sea)
            Text(title).font(.system(size: 13))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var calendarCells: some View {
        let count = stats.dates.count
        let columns = count <= 7 ? min(4, max(1, count)) : (count <= 20 ? 5 : 7)
        let rows = max(1, (count + columns - 1) / columns)
        let height = (265 - CGFloat(rows - 1) * 5) / CGFloat(rows)
        return VStack(spacing: 5) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(0..<columns, id: \.self) { column in
                        let i = row * columns + column
                        if i < stats.dates.count {
                            dailyCell(i, height: height)
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: height)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 24)
    }

    private func dailyCell(_ i: Int, height: CGFloat) -> some View {
        let day = stats.dates[i]
        let month = calendar.component(.month, from: day)
        let number = calendar.component(.day, from: day)
        let count = stats.counts[i]
        return VStack(spacing: 3) {
            Text("\(month)/\(number)").font(.system(size: height > 80 ? 16 : 12, weight: .medium))
            Text(String(count)).font(.system(size: height > 80 ? 25 : 17, weight: .bold, design: .rounded))
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .foregroundStyle(count == 0 ? ink.opacity(0.65) : sea)
        .background(sea.opacity(count == 0 ? 0.04 : 0.13), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(date: .abbreviated, time: .omitted))
        .accessibilityValue(F("记录 %d 次", count))
    }

    private var compactCells: some View {
        let rows = (stats.dates.count + 6) / 7
        let rowHeight = (265 - CGFloat(rows - 1) * 2) / CGFloat(rows)
        return VStack(spacing: 2) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(0..<7, id: \.self) { column in
                        let i = row * 7 + column
                        if i < stats.dates.count {
                            compactDay(i, height: rowHeight)
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: rowHeight)
                        }
                    }
                }
            }
        }.padding(.horizontal, 24)
    }

    private func compactDay(_ i: Int, height: CGFloat) -> some View {
        let day = stats.dates[i]
        let month = calendar.component(.month, from: day)
        let number = calendar.component(.day, from: day)
        let count = stats.counts[i]
        return HStack(spacing: 2) {
            Text("\(month)/\(number)").font(.system(size: 10))
            Spacer(minLength: 0)
            Text(String(count)).font(.system(size: 12, weight: .bold))
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity).frame(height: height)
        .background(sea.opacity(count == 0 ? 0.04 : 0.13), in: RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(date: .abbreviated, time: .omitted))
        .accessibilityValue(F("记录 %d 次", count))
    }

    private var yearMatrix: some View {
        var rows: [Date: [Int: Int]] = [:]
        for (i, day) in stats.dates.enumerated() {
            let month = calendar.dateInterval(of: .month, for: day)?.start ?? day
            rows[month, default: [:]][calendar.component(.day, from: day)] = i
        }
        let months = rows.keys.sorted()
        let rowHeight = (248 - CGFloat(months.count) * 2) / CGFloat(max(1, months.count))
        return VStack(spacing: 2) {
            HStack(spacing: 1) {
                Color.clear.frame(width: 39, height: 15)
                ForEach(1...31, id: \.self) { day in
                    Text(String(day)).frame(width: 12, height: 15)
                }
            }
            .font(.system(size: 8.5, weight: .bold))
            ForEach(months, id: \.self) { month in
                HStack(spacing: 1) {
                    Text(String(Day.key(month, calendar).prefix(7)))
                        .font(.system(size: 9, weight: .semibold)).frame(width: 39)
                    ForEach(1...31, id: \.self) { day in
                        if let i = rows[month]?[day] {
                            yearDay(i, height: rowHeight)
                        } else {
                            Color.clear.frame(width: 12, height: rowHeight)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func yearDay(_ i: Int, height: CGFloat) -> some View {
        let count = stats.counts[i]
        let opacity = min(0.43, 0.045 + Double(count) * 0.11)
        return Text(String(count))
            .font(.system(size: 9.5, weight: count == 0 ? .regular : .bold))
            .minimumScaleFactor(0.45)
            .frame(width: 12, height: height)
            .background(sea.opacity(opacity), in: RoundedRectangle(cornerRadius: 2))
            .accessibilityLabel(stats.dates[i].formatted(date: .abbreviated, time: .omitted))
            .accessibilityValue(F("记录 %d 次", count))
    }

    private var forms: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(stats.types.indices, id: \.self) { index in
                let count = stats.types[index]
                let ratio = CGFloat(count) / CGFloat(max(1, stats.types.max() ?? 0))
                VStack(spacing: 5) {
                    Text(String(count)).font(.system(size: 16, weight: .bold))
                    Capsule().fill(sea.opacity(0.07))
                        .overlay(alignment: .bottom) {
                            if count > 0 {
                                Capsule().fill(sea).frame(height: max(3, 44 * ratio))
                            }
                        }
                        .frame(width: 19, height: 44)
                    Text(F("第 %d 型", index + 1)).font(.system(size: 12, weight: .medium))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 10)
    }

    @MainActor
    func render() -> UIImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = stats.dates.count > 91 ? 6 : 4
        renderer.isOpaque = true
        return renderer.uiImage
    }

    @MainActor
    func pdf() -> Data? {
        guard let image = render() else { return nil }
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            image.draw(in: page)
        }
    }
}

func csvData(_ entries: [Entry], days: [DayRecord], profileCode: String) -> Data {
    let calendar = Day.calendar(mondayFirst: true)
    let timestamp = ISO8601DateFormatter()
    timestamp.timeZone = calendar.timeZone

    func escaped(_ text: String) -> String {
        let leading = text.trimmingCharacters(in: .whitespacesAndNewlines).first
        let formula = leading.map { "=+-@".contains($0) } ?? false
        let value = (formula ? "'" : "") + text
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    var rows: [String] = []
    func write(_ fields: [String]) { rows.append(fields.map(escaped).joined(separator: ",")) }
    let codeHeader = entries.isEmpty && days.isEmpty ? L("档案代号") + " · " + profileCode : L("档案代号")
    write([codeHeader, L("项目"), L("时间"), L("布里斯托分型"), L("颜色"), L("量"), L("用时（分钟）"),
           L("腹痛程度"), L("胀气"), L("服药"), L("备注"), L("喝水（杯）"), L("饮食标签"),
           L("运动（分钟）"), L("睡眠（小时）")])
    for entry in entries.sorted(by: { $0.date < $1.date }) {
        let details: [String]
        if entry.detailsConfirmed {
            details = [String(entry.type), entry.color > 0 ? LogKey.colors[entry.color] : "",
                       entry.amount > 0 ? LogKey.amounts[entry.amount] : "",
                       entry.minutes > 0 ? String(entry.minutes) : "", String(entry.pain),
                       entry.bloating ? L("是") : L("否"), entry.medicine ? L("是") : L("否"), entry.note]
        } else {
            details = Array(repeating: "", count: 8)
        }
        write([profileCode, L("记录"), timestamp.string(from: entry.date)] + details + ["", "", "", ""])
    }
    for day in days.sorted(by: { $0.day < $1.day }) {
        let foods = day.foods.map(FoodTag.title).joined(separator: " | ")
        write([profileCode, L("日常"), day.day.key, "", "", "", "", "", "", "", "",
               String(day.water), foods, String(day.exercise), String(day.sleep)])
    }
    return Data(("\u{FEFF}" + rows.joined(separator: "\r\n") + "\r\n").utf8)
}
