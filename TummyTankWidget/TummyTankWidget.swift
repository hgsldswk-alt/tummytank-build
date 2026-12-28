import SwiftUI
import WidgetKit
import AppIntents

private struct WidgetSnapshot: TimelineEntry {
    let date: Date
    let profileID: UUID
    let name: String
    let pro: Bool
    let hidden: Bool
    let theme: Int
    let count: Int
    let last: Date?
    let species: [Int]
    let clarity: Clarity
    var unavailable = false

    func prepare(for family: WidgetFamily) -> Self {
        if !unavailable && (pro || family == .systemSmall) {
            switch family {
            case .systemMedium:
                if hidden {
                    Art.preload(["TankCurtain"])
                } else {
                    let sprites = species.isEmpty ? ["Diver"] : species.map(creatureAsset)
                    Art.preload(["Tank\(theme)", "AirBubble", "WaterPlant"] + sprites)
                }
            case .systemSmall:
                Art.preload([hidden ? "TankCurtain" : creatureAsset(species.last ?? -1)])
            default:
                Art.preload(["TabTank"])
            }
        }
        return self
    }
}

private struct TankProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetSnapshot {
        WidgetSnapshot(date: Date(), profileID: TankData.ownerID, name: "", pro: true, hidden: false,
                       theme: 0, count: 2, last: Date().addingTimeInterval(-7200),
                       species: [3, 5, 1, 2, 0, 4, 7], clarity: .clear).prepare(for: context.family)
    }

    func getSnapshot(in context: Context, completion: @escaping (WidgetSnapshot) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current().prepare(for: context.family))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetSnapshot>) -> Void) {
        let item = current().prepare(for: context.family)
        let retry = item.date.addingTimeInterval(item.unavailable ? 900 : 3600)
        let calendar = Day.calendar(mondayFirst: true)
        guard let midnight = calendar.dateInterval(of: .day, for: item.date)?.end else {
            completion(Timeline(entries: [item], policy: .after(retry)))
            return
        }
        let tomorrow = WidgetSnapshot(date: midnight, profileID: item.profileID, name: item.name,
                                      pro: item.pro, hidden: item.hidden, theme: item.theme,
                                      count: 0, last: item.last, species: item.species,
                                      clarity: TankMetrics.water(last: item.last, now: midnight, calendar: calendar),
                                      unavailable: item.unavailable)
        completion(Timeline(entries: [item, tomorrow], policy: .after(min(midnight, retry))))
    }

    private func current() -> WidgetSnapshot {
        let now = Date()
        let pro = AccessCache.unlocked
        guard let data = try? TankStorage.load() else {
            return WidgetSnapshot(date: now, profileID: TankData.ownerID, name: "", pro: pro, hidden: true,
                                  theme: 0, count: 0, last: nil, species: [], clarity: .clear, unavailable: true)
        }
        let profile = data.activeProfile(pro: pro)
        let hidden = data.settings.locked
        let logs = hidden ? [] : data.entries(for: profile.id)
        let m = TankMetrics.evaluate(logs, now: now, calendar: data.calendar, pro: pro)
        return WidgetSnapshot(date: now, profileID: profile.id, name: hidden ? "" : profile.name,
                              pro: pro, hidden: hidden, theme: pro ? data.settings.theme : 0,
                              count: m.today, last: m.last, species: Array(m.species.suffix(9)), clarity: m.clarity)
    }
}

private struct TankWidgetView: View {
    let entry: WidgetSnapshot
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetContentMargins) private var margins
    private var premium: Bool { family != .systemSmall && !entry.pro }

    var body: some View {
        Group {
            if entry.unavailable { Image(systemName: "lock.fill").accessibilityLabel(L("解锁查看")) }
            else if premium {
                VStack(spacing: 3) {
                    Image(systemName: "lock.fill")
                    if family != .accessoryCircular { Text(L("高级版")).font(.caption.bold()) }
                }.accessibilityLabel(L("高级版"))
            } else { content }
        }
        .padding(family == .systemSmall ? EdgeInsets() : margins)
        .widgetURL(URL(string: premium ? "tummytank://unlock" : "tummytank://home"))
        .containerBackground(for: .widget) { Color.foam }
    }

    private var action: AddVisit { AddVisit(profileID: entry.profileID, small: family == .systemSmall) }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular:
            Button(intent: action) {
                ZStack {
                    AccessoryWidgetBackground()
                    HStack(spacing: 1) {
                        tankIcon(size: 23)
                        Image(systemName: "plus").font(.caption.bold())
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Circle())
            }.buttonStyle(.plain).accessibilityLabel(L("记一下"))
        case .accessoryRectangular:
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        tankIcon(size: 13)
                        Text(entry.hidden ? L("鱼缸") : L("距上次")).font(.caption)
                            .lineLimit(1).minimumScaleFactor(0.65)
                    }
                    if entry.hidden { Image(systemName: "lock.fill") }
                    else if let last = entry.last {
                        Text(last, style: .relative).font(.headline).lineLimit(1)
                            .minimumScaleFactor(0.65).privacySensitive()
                    } else { Text("—") }
                }
                Spacer(minLength: 0)
                Button(intent: action) {
                    Image(systemName: "plus.circle.fill").font(.title2)
                        .frame(width: 36, height: 42).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(L("记一下"))
            }
        case .systemMedium:
            HStack(spacing: 12) {
                TankView(species: entry.species, theme: entry.theme, clarity: entry.clarity,
                         still: true, curtained: entry.hidden, miniature: true)
                    .frame(maxWidth: .infinity).privacySensitive()
                VStack(spacing: 8) {
                    caption
                    Button(intent: action) { pill }.buttonStyle(.plain)
                }.frame(maxWidth: 132)
            }
        default:
            Button(intent: action) {
                VStack(spacing: 3) {
                    caption
                    Group {
                        if entry.hidden {
                            Art.image("TankCurtain").resizable().scaledToFit()
                        } else {
                            CreatureView(species: entry.species.last ?? -1)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(-1).accessibilityHidden(true).privacySensitive()
                    pill
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(margins).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func tankIcon(size: CGFloat) -> some View {
        Art.image("TabTank").renderingMode(.template).resizable().scaledToFit()
            .frame(width: size, height: size).accessibilityHidden(true)
    }

    @ViewBuilder private var caption: some View {
        if entry.hidden { Label(L("鱼缸"), systemImage: "lock.fill").font(.headline) }
        else {
            VStack(spacing: 1) {
                if !entry.name.isEmpty {
                    Text(entry.name).font(.caption2).lineLimit(1)
                }
                Text(F("今天 %d 次", entry.count)).font(.headline).foregroundStyle(Color.abyss)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }.privacySensitive()
        }
    }

    private var pill: some View {
        Label(L("记一下"), systemImage: "plus")
            .font(.subheadline.bold()).foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(Color.recordFill, in: Capsule())
    }
}

@main
struct TummyTankWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: tankWidgetKind, provider: TankProvider()) { entry in
            TankWidgetView(entry: entry)
        }
        .configurationDisplayName(Text(L("鱼缸")))
        .description(Text(L("轻点加号记录一次，无需打开应用。")))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}
