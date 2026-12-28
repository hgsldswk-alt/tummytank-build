import SwiftUI

extension Profile {
    var title: String { name.isEmpty ? L("本人") : name }
}

@MainActor
struct HomeView: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding var tab: Int
    @State private var fresh: UUID?
    @State private var sharing = false
    @State private var visible = false

    @ScaledMetric(relativeTo: .largeTitle) private var heading: CGFloat = 51
    @ScaledMetric(relativeTo: .title3) private var statSize: CGFloat = 21

    var body: some View {
        GeometryReader { proxy in
            let metrics = store.metrics
            ScrollView {
                content(metrics, size: proxy.size)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(fresh == nil)
            }
            .scrollIndicators(.hidden)
        }
        .tankPage()
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $sharing) { TankShareView() }
        .sensoryFeedback(.success, trigger: store.arrival) { _, next in next != nil }
        .onAppear { visible = true }
        .onChange(of: store.profile.id) { _, _ in fresh = nil }
        .onDisappear {
            visible = false
            fresh = nil
        }
    }

    @ViewBuilder
    private func content(_ metrics: TankMetrics, size: CGSize) -> some View {
        let day = CivilDay(store.now, store.calendar)
        if size.width >= 860 && size.width > size.height * 1.08 {
            let total = min(1040, size.width * 0.92)
            let width = min(total * 0.53, max(390, size.height * 0.75))
            HStack(alignment: .top, spacing: 28) {
                cover(metrics, width: width, scale: width / 350)
                VStack(spacing: 18) {
                    DailyView(day: day, bubbleSize: 64)
                    shortcuts
                    history(metrics)
                }
            }
            .frame(width: total).padding(.top, 26)
        } else {
            let width = min(560, size.width * 0.895, max(280, size.height * 0.555))
            let scale = width / 350
            VStack(spacing: 18) {
                VStack(spacing: 13 * scale) {
                    cover(metrics, width: width, scale: scale)
                    DailyView(day: day, bubbleSize: 58 * scale)
                }
                .padding(.top, 22 * scale)
                .padding(.bottom, 14 * scale)
                .frame(minHeight: size.height)
                shortcuts
                history(metrics)
            }
            .frame(width: width)
        }
    }

    private func cover(_ metrics: TankMetrics, width: CGFloat, scale: CGFloat) -> some View {
        let corner = 15 * scale
        return VStack(spacing: 0) {
            header(scale: scale)
                .padding(.top, 21 * scale)
                .padding(.bottom, 18 * scale)
            summary(metrics)
                .padding(.horizontal, 23 * scale)
                .padding(.bottom, 6 * scale)
            aquarium(metrics)
                .frame(width: width * 0.866)
            recordButton(today: metrics.today, scale: scale)
                .frame(width: width * (textSize.isAccessibilitySize ? 0.90 : 0.66))
                .padding(.vertical, 16 * scale)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.paperShadow.opacity(0.09)).frame(height: 1)
                }
        }
        .frame(width: width)
        .background {
            ZStack {
                PaperSurface(radius: corner).rotationEffect(.degrees(-2.1))
                PaperSurface(radius: corner).rotationEffect(.degrees(2.1))
                PaperSurface(radius: corner)
            }
        }
    }

    private func header(scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            NavigationLink { PrivacyView() } label: {
                headerIcon(store.data.settings.locked ? "lock.fill" : "lock.open")
            }.accessibilityLabel(L("应用锁"))
            Menu {
                ForEach(store.data.profiles) { profile in
                    Button { store.select(profile.id) } label: {
                        Label(store.data.displayTitle(for: profile),
                              systemImage: store.profile.id == profile.id ? "checkmark" : "person")
                    }
                }
                Button { tab = 4 } label: { Label(L("管理档案"), systemImage: "person.2.fill") }
            } label: {
                HStack(spacing: 3) {
                    Text(store.profile.name.isEmpty ? L("肚肚鱼缸") : store.data.displayTitle(for: store.profile))
                        .font(.system(size: min(62, heading * scale), weight: .heavy, design: .rounded))
                        .tracking(1.2 * scale)
                        .lineLimit(1).minimumScaleFactor(0.42)
                        .foregroundStyle(Color.abyss)
                        .shadow(color: Color.paperShadow.opacity(0.18), radius: 1.5, y: 2)
                    if store.data.profiles.count > 1 {
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: max(44, 62 * scale))
                .contentShape(Rectangle())
            }
            .accessibilityLabel(L("切换档案") + " · " + store.data.displayTitle(for: store.profile))
            Button { sharing = true } label: { headerIcon("square.and.arrow.up") }
                .accessibilityLabel(L("分享本周鱼缸")).accessibilityIdentifier("tank.share")
        }
        .padding(.horizontal, 7 * scale)
    }

    private func headerIcon(_ icon: String) -> some View {
        Image(systemName: icon).font(.subheadline.weight(.medium))
            .foregroundStyle(Color.blueInk)
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private func summary(_ metrics: TankMetrics) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 2))
        let today = stat(L("今天"), metrics.today == 1 ? L("1 次") : F("%d 次", metrics.today))
        return layout {
            if metrics.today > 0 && fresh == nil {
                statusAnchor(today.accessibilityHint(status(metrics)))
            } else {
                today
            }
            stat(L("连续"), metrics.streak == 1 ? L("1 天") : F("%d 天", metrics.streak))
            stat(L("距上次"), elapsed(metrics.last, now: store.now, calendar: store.calendar))
        }
    }

    private func statusAnchor<Content: View>(_ content: Content) -> some View {
        content.accessibilityIdentifier("tank.status")
    }

    private func stat(_ title: String, _ value: String) -> some View {
        let large = textSize.isAccessibilitySize
        let layout = large ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 3))
        return layout {
            Text(title).font(.callout.weight(.medium)).foregroundStyle(Color.blueInk)
                .lineLimit(1).minimumScaleFactor(0.65)
            if large { Spacer(minLength: 0) }
            Text(value).font(.system(size: statSize, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color.abyss).lineLimit(1).minimumScaleFactor(0.55)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func status(_ metrics: TankMetrics) -> String {
        if fresh != nil { return L("欢迎新成员") }
        guard let last = metrics.last else { return L("记第一下，放进第一条鱼") }
        switch Day.distance(last, store.now, store.calendar) {
        case 0: return L("今天记过了")
        case 1: return L("昨天记过")
        case 2: return L("有两天没记录了")
        default: return L("好几天没记录了，不舒服请看医生")
        }
    }

    private func aquarium(_ metrics: TankMetrics) -> some View {
        let needsNote = fresh != nil || metrics.today == 0
        return VStack(spacing: 0) {
            ZStack {
                statusText(L("好几天没记录了，不舒服请看医生"))
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .hidden().accessibilityHidden(true)
                if needsNote {
                    statusAnchor(statusText(status(metrics)))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(Color.ocean.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.bottom, 10)
            NavigationLink {
                ThemesView()
            } label: {
                TankView(members: metrics.members, theme: store.theme, clarity: metrics.clarity,
                         arrival: fresh, still: !visible || store.demo != nil, onJoined: showDetails)
                    .aspectRatio(1.6, contentMode: .fit)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("鱼缸主题") + " · " + themeName(store.theme))
            .accessibilityValue(metrics.members.isEmpty ? L("小潜水员") : L("游动的伙伴") + " · " + String(metrics.members.count))
        }
    }

    private func statusText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.blueInk)
            .multilineTextAlignment(.center)
    }

    private func recordButton(today: Int, scale: CGFloat) -> some View {
        Button(action: record) {
            HStack(spacing: 9) {
                Art.image("RecordIcon").resizable().scaledToFit()
                    .frame(width: 21 * scale, height: 21 * scale)
                    .accessibilityHidden(true)
                Text(L("记录一次"))
                    .font(.system(size: min(32, statSize * scale), weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            .frame(minHeight: 47 * scale)
        }
        .buttonStyle(OceanButton(prominent: true)).disabled(fresh != nil)
        .accessibilityValue(String(today))
        .accessibilityIdentifier("tank.add")
    }

    private var shortcuts: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            NavigationLink { ThemesView() } label: {
                shortcut("TabTank", L("鱼缸主题"), themeName(store.theme))
            }
            NavigationLink { WidgetGuide() } label: {
                shortcut("RecordIcon", L("小组件"), L("一键记录"))
            }.accessibilityIdentifier("tank.widgets")
        }
        .buttonStyle(.plain)
    }

    private func shortcut(_ art: String, _ title: String, _ caption: String) -> some View {
        HStack(spacing: 8) {
            Art.image(art).renderingMode(.template).resizable().scaledToFit()
                .frame(width: 23, height: 23).foregroundStyle(Color.ocean)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Color.abyss)
                Text(caption).font(.caption).foregroundStyle(Color.blueInk)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(Color.blueInk)
        }
        .padding(12).frame(maxWidth: .infinity, minHeight: 62).contentShape(Rectangle())
        .background { PaperSurface(radius: 17) }
    }

    private func record() {
        guard fresh == nil else { return }
        let entry = Entry(profileID: store.profile.id, date: store.demo == nil ? Date() : store.now)
        guard store.save(entry) else { return }
        fresh = entry.id
        if reduced { showDetails(entry.id) }
    }

    private func showDetails(_ id: UUID) {
        guard fresh == id else { return }
        fresh = nil
        guard visible, tab == 0, !sharing,
              let entry = store.data.logs.first(where: { $0.id == id }),
              entry.profileID == store.profile.id else { return }
        store.openLog(entry, isNew: true)
    }

    private func history(_ metrics: TankMetrics) -> some View {
        let today = store.entries.filter { $0.date <= store.now && store.calendar.isDate($0.date, inSameDayAs: store.now) }
        return LazyVStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("今天的记录")).font(.headline).foregroundStyle(Color.abyss)
                    if metrics.today > 0 && fresh == nil { statusText(status(metrics)) }
                }
                Spacer()
                Button { tab = 1 } label: {
                    Label(L("全部历史"), systemImage: "calendar")
                }.font(.subheadline).accessibilityIdentifier("tank.history")
            }
            if today.isEmpty {
                Text(L("今天还没有记录")).font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(today.enumerated()), id: \.element.id) { index, item in
                Divider()
                Button { store.openLog(item, isNew: false) } label: {
                    HStack(spacing: 10) {
                        CreatureView(species: metrics.creatures[item.id] ?? 0)
                            .frame(width: 48, height: 44).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(F("第 %d 次", today.count - index)).font(.headline)
                            Text(item.detailsConfirmed ? LogKey.form(item.type) : L("详情未填"))
                                .font(.caption).foregroundStyle(.secondary)
                            if !item.note.isEmpty { Text(item.note).font(.caption).lineLimit(2) }
                        }
                        Spacer()
                        Text(item.date, style: .time).font(.subheadline.monospacedDigit())
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(fresh != nil)
            }
        }.tankCard()
    }
}

struct WidgetGuide: View {
    @EnvironmentObject private var store: TankStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    TankView(species: [4, 1, 3, 0, 6], theme: store.theme, clarity: .clear, still: true, miniature: true)
                        .aspectRatio(1.6, contentMode: .fit).frame(maxWidth: 236)
                    VStack(spacing: 12) {
                        Text(F("今天 %d 次", store.metrics.today)).font(.headline)
                        Label(L("记一下"), systemImage: "plus").font(.subheadline.bold())
                            .foregroundStyle(.white).padding(10).background(Color.recordFill, in: Capsule())
                    }
                }.tankCard().accessibilityElement(children: .combine)
                VStack(alignment: .leading, spacing: 14) {
                    Text(L("桌面小组件")).font(.title3.bold())
                    Text(L("长按主屏幕空白处，选择编辑并添加小组件，搜索「鱼缸」。免费小号点一下就记。"))
                    Divider()
                    Text(L("锁屏小组件")).font(.title3.bold())
                    Text(L("长按锁屏，选择自定，在时间下方添加鱼缸。圆形点一下就记，长条还能看距上次多久。"))
                    Text(L("组件跟随当前档案。开启应用锁后会隐藏详情，仍可快速记录。"))
                        .font(.footnote).foregroundStyle(Color.blueInk)
                }.foregroundStyle(Color.abyss).tankCard()
                if !store.pro {
                    Button(L("解锁中号与锁屏组件")) { store.showPaywall = true }.buttonStyle(OceanButton())
                }
            }.frame(maxWidth: 560).padding(20).frame(maxWidth: .infinity)
        }.tankPage().navigationTitle(L("一键记录")).navigationBarTitleDisplayMode(.inline)
    }
}
