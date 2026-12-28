import SwiftUI
import UIKit

private struct WeeklyCard: View {
    let species: [Int]
    let theme: Int
    let dates: String

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Text(L("这一周的鱼缸"))
                .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                .lineLimit(1).minimumScaleFactor(0.66)
            Text(dates).font(.headline.monospacedDigit()).foregroundStyle(Color.ocean)
                .padding(.top, 7)
            Spacer(minLength: 0)
            TankView(species: species, theme: theme, clarity: .clear, still: true)
                .frame(width: 304, height: 190)
            Divider()
            HStack(spacing: 10) {
                Art.image("Shell").resizable().scaledToFit()
                    .frame(width: 42, height: 36).accessibilityHidden(true)
                Text(themeName(theme)).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.72)
            }
            .frame(height: 82)
        }
        .padding(.horizontal, 12).frame(width: 328, height: 418)
        .foregroundStyle(Color.abyss)
        .background(PaperSurface(radius: 22))
        .padding(16).background(DeskBackground())
        .environment(\.dynamicTypeSize, .medium)
        .environment(\.colorScheme, .light)
    }
}

struct TankShareView: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.dismiss) private var dismiss
    @State private var offset = 0
    @State private var image: UIImage?
    @State private var sharing = false
    @State private var failed = false

    private var week: DateInterval {
        let date = store.calendar.date(byAdding: .weekOfYear, value: offset, to: store.now) ?? store.now
        return store.calendar.dateInterval(of: .weekOfYear, for: date) ?? DateInterval(start: date, duration: 604800)
    }

    private var card: WeeklyCard {
        let range = week
        let formatter = DateIntervalFormatter()
        formatter.dateTemplate = "MMMd"
        formatter.calendar = store.calendar
        let dates = formatter.string(from: range.start, to: range.end.addingTimeInterval(-1))
        let all = store.metrics.creatures
        let entries = store.entries.filter { $0.date <= store.now && $0.date >= range.start && $0.date < range.end }
        let species = entries.prefix(30).reversed().compactMap { all[$0.id] }
        return WeeklyCard(species: species, theme: store.theme, dates: dates)
    }

    private var weekControls: some View {
        HStack(spacing: 4) {
            Button { offset -= 1 } label: {
                Label(L("上一周"), systemImage: "chevron.left")
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            Spacer(minLength: 4)
            Button { offset = 0 } label: {
                Text(L("本周")).multilineTextAlignment(.center).frame(minHeight: 44)
            }
            .disabled(offset == 0)
            Spacer(minLength: 4)
            Button { offset += 1 } label: {
                Label(L("下一周"), systemImage: "chevron.right")
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .disabled(offset == 0)
        }
    }

    var body: some View {
        let preview = card
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ViewThatFits(in: .horizontal) {
                        weekControls.labelStyle(.titleAndIcon)
                        weekControls.labelStyle(.iconOnly)
                    }
                    .frame(minHeight: 44).padding(.horizontal, 12).padding(.vertical, 5)
                    .background(PaperSurface(radius: 19))
                    GeometryReader { proxy in
                        preview.scaleEffect(proxy.size.width / 360, anchor: .topLeading)
                    }
                    .aspectRatio(0.8, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .shadow(color: Color.black.opacity(0.08), radius: 12, y: 5)
                    Text(L("图片只展示一周的水族伙伴、日期和主题。"))
                        .font(.footnote).foregroundStyle(Color.abyss)
                    Button {
                        let renderer = ImageRenderer(content: preview)
                        renderer.scale = 3
                        image = renderer.uiImage
                        if image != nil { sharing = true } else { failed = true }
                    } label: { Label(L("分享鱼缸图"), systemImage: "square.and.arrow.up") }
                        .buttonStyle(OceanButton())
                }.frame(maxWidth: 420).padding(20).frame(maxWidth: .infinity)
            }
            .tankPage().navigationTitle(L("分享鱼缸图")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
            .sheet(isPresented: $sharing) { if let image { ShareSheet(items: [image]) } }
            .alert(L("生成图片失败，请重试。"), isPresented: $failed) { Button(L("好"), role: .cancel) {} }
        }
    }
}
