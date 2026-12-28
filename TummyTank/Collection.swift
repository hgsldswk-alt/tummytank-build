import SwiftUI

struct CollectionView: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let metrics = store.metrics
        let width: CGFloat = typeSize.isAccessibilitySize ? 196 : 100
        let header = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header {
                    CreatureView(species: metrics.species.last ?? -1)
                        .frame(width: 78, height: 72).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(F("已遇见 %d / 24", metrics.unlocked.count))
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .foregroundStyle(Color.abyss).accessibilityIdentifier("collection.ready")
                        ProgressView(value: Double(metrics.unlocked.count), total: 24).tint(Color.coral)
                        Text(L("分型、连续天数和当天次数决定谁来做客。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.tankCard()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 10)], spacing: 12) {
                    ForEach(0..<24, id: \.self) { number in
                        let met = metrics.unlocked.contains(number)
                        let gated = number >= 8 && !store.pro
                        if gated {
                            Button { store.showPaywall = true } label: { tile(number, met: false, gated: true) }
                                .buttonStyle(.plain)
                        } else {
                            NavigationLink { CreatureDetail(number: number) } label: {
                                tile(number, met: met, gated: false)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.frame(maxWidth: 800).padding(16).frame(maxWidth: .infinity)
        }.tankPage().navigationTitle(L("图鉴"))
    }

    private func tile(_ id: Int, met: Bool, gated: Bool) -> some View {
        VStack(spacing: 6) {
            CreatureView(species: id, silhouette: !met)
                .frame(height: typeSize.isAccessibilitySize ? 112 : 76)
                .padding(.horizontal, 6)
                .accessibilityHidden(true)
            Text(creatureName(id)).font(.subheadline.bold()).foregroundStyle(Color.abyss)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true).minimumScaleFactor(0.75)
            Label(gated ? L("高级版") : (met ? L("已遇见") : L("未遇见")),
                  systemImage: gated ? "lock.fill" : (met ? "checkmark.circle.fill" : "circle"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(met ? Color.ocean : Color.secondary)
        }
        .padding(.horizontal, 5).padding(.vertical, 12).frame(maxWidth: .infinity)
        .background { PaperSurface(radius: 18) }
        .overlay(alignment: .topTrailing) {
            if id >= 20 {
                Image(systemName: id < 22 ? "sparkle" : "gift.fill").foregroundStyle(Color.coral)
                    .padding(7).accessibilityLabel(id < 22 ? L("稀有") : L("节日"))
            }
        }.accessibilityElement(children: .combine)
    }
}

private struct CreatureDetail: View {
    let number: Int
    @EnvironmentObject private var store: TankStore

    var body: some View {
        let encountered = store.metrics.creatures
        let visits = store.entries.filter { encountered[$0.id] == number }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TankView(species: [number], theme: store.theme, clarity: .clear, silhouette: visits.isEmpty)
                Text(creatureName(number)).font(.system(.title, design: .rounded, weight: .heavy))
                Text(creatureDescription(number))
                Label(hint, systemImage: "sparkles").foregroundStyle(Color.ocean)
                Divider()
                Text(F("遇见 %d 次", visits.count)).font(.headline)
                if let date = visits.last?.date {
                    LabeledContent(L("初次见面")) { Text(date, style: .date) }
                }
                if let date = visits.first?.date {
                    LabeledContent(L("最近见面")) { Text(date, style: .date) }
                }
            }
            .foregroundStyle(Color.abyss)
            .frame(maxWidth: 560, alignment: .leading).tankCard()
            .padding(16).frame(maxWidth: .infinity)
        }.tankPage().navigationTitle(L("图鉴")).navigationBarTitleDisplayMode(.inline)
    }

    private var hint: String {
        switch number {
        case 20: return L("连续记录第 7 天的稀有访客")
        case 21: return L("连续记录第 14 天的稀有访客")
        case 22: return L("每年元旦的第一位访客")
        case 23: return L("每年圣诞节的第一位访客")
        default: return L("分型、连续天数和当天次数决定谁来做客。")
        }
    }
}

struct ThemesView: View {
    @EnvironmentObject private var store: TankStore

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 246), spacing: 16)], spacing: 18) {
                ForEach(0..<6, id: \.self) { i in
                    let gated = !store.pro && i > 0
                    Button {
                        if gated { store.showPaywall = true }
                        else { store.update { $0.settings.theme = i } }
                    } label: {
                        VStack(spacing: 10) {
                            TankView(species: specimens(i), theme: i, clarity: .clear, still: true, miniature: true)
                                .accessibilityHidden(true)
                            HStack {
                                Text(themeName(i)).font(.headline).foregroundStyle(Color.abyss)
                                Spacer()
                                Image(systemName: gated ? "lock.fill" : (store.theme == i ? "checkmark.circle.fill" : "circle"))
                                    .foregroundStyle(gated ? Color.secondary : Color.ocean)
                            }.padding(.horizontal, 5)
                        }
                        .padding(14).background { PaperSurface(radius: 22) }
                        .overlay {
                            if store.theme == i {
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .strokeBorder(Color.ocean.opacity(0.72), lineWidth: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(themeName(i) + (gated ? " · " + L("高级版") : ""))
                    .accessibilityAddTraits(store.theme == i ? .isSelected : [])
                }
            }.frame(maxWidth: 780).padding(16).frame(maxWidth: .infinity)
        }.tankPage().navigationTitle(L("鱼缸主题"))
            .onAppear { Art.preload(Art.miniatures) }
            .sensoryFeedback(.selection, trigger: store.theme)
    }

    private func specimens(_ theme: Int) -> [Int] {
        switch theme {
        case 1: return [3, 7, 13, 10]
        case 2: return [8, 21, 8, 22]
        case 3: return [12, 20, 15, 18]
        case 4: return [2, 5, 14, 17]
        case 5: return [3, 11, 20, 9]
        default: return [0, 1, 2, 3, 4]
        }
    }
}
