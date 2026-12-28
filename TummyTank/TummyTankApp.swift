import SwiftUI
import UIKit
import Combine
import BackgroundTasks

@main
@MainActor
struct TummyTankApp: App {
    @StateObject private var store = TankStore()
    @Environment(\.scenePhase) private var phase

    init() {
        Art.preloadApp()
    }

    var body: some Scene {
        WindowGroup {
            TankRoot()
                .environmentObject(store)
                .environment(\.calendar, store.calendar)
                .tint(Color.ocean)
                .background(SwitcherShield().allowsHitTesting(false))
                .onChange(of: store.theme, initial: true) { _, theme in
                    Art.preload(["Tank\(theme)"])
                }
                .onChange(of: store.locked, initial: true) { _, locked in
                    if locked { Art.preload(["TankCurtain"]) }
                }
                .onChange(of: store.showPaywall, initial: true) { _, showing in
                    if showing || store.demo == "paywall" { Art.preload(["Tank5"]) }
                }
                .task { await store.listenForPurchases() }
                .onChange(of: phase, initial: true) { _, next in
                    store.sceneChanged(next)
                    if next == .active {
                        Task { await store.refreshEntitlements() }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    if phase == .active { store.activate() }
                }
                .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
                    if phase == .active { store.tick() }
                }
                .alert(L("提示"), isPresented: Binding(
                    get: { store.errorText != nil && store.editor == nil && !store.checkDraft },
                    set: { if !$0 { store.errorText = nil } }
                )) {
                    Button(L("好")) { store.errorText = nil }
                } message: { Text(store.errorText ?? "") }
        }
        .backgroundTask(.appRefresh(Maintenance.identifier)) { await Maintenance.run() }
    }
}

private struct TankRoot: View {
    @EnvironmentObject private var store: TankStore
    @State private var tab = 0
    @State private var openedDemo = false

    var body: some View {
        Group {
            if store.locked {
                LockScreen()
            } else if store.unavailable {
                NavigationStack {
                    VStack {
                        Text(L("暂时无法读取本机记录。可重试或从备份恢复。")).padding()
                        Button(L("重试")) { store.activate() }
                        BackupView()
                    }
                }
            } else {
                content.id(store.revision)
                    .safeAreaInset(edge: .top) {
                        if store.backupPending {
                            HStack {
                                Label(L("自动备份失败，请检查可用空间。"), systemImage: "exclamationmark.triangle")
                                    .font(.footnote)
                                Spacer()
                                Button(L("重试")) { store.makeBackup() }
                                    .frame(minHeight: 44)
                            }
                            .padding(.horizontal).background(.regularMaterial)
                        }
                    }
                    .sheet(isPresented: $store.showPaywall) { PaywallView() }
                    .sheet(item: $store.editor) { session in
                        switch session.content {
                        case .daily(let draft):
                            DailyEditor(session: draft)
                        case .log(let draft):
                            if draft.fromCalendar {
                                LogEditor(session: draft)
                            } else {
                                LogEditor(session: draft)
                                    .presentationDetents([.medium, .large])
                                    .presentationDragIndicator(.visible)
                            }
                        }
                    }
                    .alert(L("锁定期间数据有变化，请核对后再保存草稿。"), isPresented: $store.checkDraft) {
                        Button(L("继续编辑")) { store.resolveDraft(keep: true) }
                        Button(L("放弃更改"), role: .destructive) { store.resolveDraft(keep: false) }
                    }
                    .onOpenURL { url in
                        guard url.scheme == "tummytank", store.demo == nil else { return }
                        store.activate()
                        if url.host == "unlock" { store.showPaywall = !store.pro }
                        else { tab = 0 }
                    }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch store.demo {
        case "paywall": PaywallView()
        case "report": NavigationStack { ReportView() }
        case "log":
            if let entry = store.entries.first {
                LogEditor(session: LogDraft(entry: entry, isNew: true, fromCalendar: false, inHistory: true))
            }
        default:
            VStack(spacing: 0) {
                TabView(selection: $tab) {
                    page(0) { HomeView(tab: $tab) }
                    page(1) { CalendarView() }
                    page(2) { StatsView() }
                    page(3) { CollectionView() }
                    page(4) { SettingsView() }
                }
                TankTabBar(selection: $tab)
            }
            .background { DeskBackground() }
            .onAppear {
                guard !openedDemo else { return }
                openedDemo = true
                switch store.demo {
                case "calendar": tab = 1
                case "stats": tab = 2
                case "collection": tab = 3
                default: break
                }
            }
        }
    }

    private func page<Content: View>(_ index: Int, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack { content() }
            .toolbar(.hidden, for: .tabBar)
            .tag(index)
    }
}

private struct TankTabBar: View {
    @Binding var selection: Int
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var textSize
    private let labels = [L("鱼缸"), L("月历"), L("统计"), L("图鉴"), L("设置")]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(labels.indices, id: \.self) { index in
                item(index)
            }
        }
        .padding(5)
        .frame(maxWidth: 560)
        .background { PaperSurface(radius: 21) }
        .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }

    private func item(_ index: Int) -> some View {
        let active = selection == index
        let color: Color = active ? .ocean : .tabInk
        return Button {
            selection = index
        } label: {
            VStack(spacing: 4) {
                Art.image(Art.tabs[index])
                    .renderingMode(scheme == .dark || active != (index == 0) ? .template : .original)
                    .resizable().scaledToFit().frame(width: 25, height: 23)
                    .shadow(color: Color.paperShadow.opacity(active ? 0.24 : 0.12), radius: 1.1, y: 1.3)
                    .accessibilityHidden(true)
                Text(labels[index])
                    .font(.system(.caption, design: .rounded, weight: active ? .bold : .semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .lineLimit(1).minimumScaleFactor(0.62)
            }
            .foregroundStyle(color)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: textSize.isAccessibilitySize ? 65 : 55)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.tabSelection.shadow(.inner(color: Color.paperShadow.opacity(0.19), radius: 3, y: 2)))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(.white.opacity(0.38), lineWidth: 1)
                        }
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(labels[index])
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Label(labels[index], image: Art.tabs[index])
        }
        .animation(reduced ? nil : .easeOut(duration: 0.15), value: active)
    }
}

private struct LockScreen: View {
    @EnvironmentObject private var store: TankStore

    var body: some View {
        VStack(spacing: 24) {
            TankView(species: [], theme: 1, clarity: .clear, still: true, curtained: true)
                .aspectRatio(1.6, contentMode: .fit)
            Button {
                Task { await store.authenticate() }
            } label: {
                Label(L("解锁查看"), systemImage: "lock.open.fill")
            }
            .buttonStyle(OceanButton()).disabled(store.authenticating)
            if store.unavailable {
                Button(L("重试")) { store.activate() }.foregroundStyle(.white)
            }
        }
        .padding(28).frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DeskBackground() }
        .environment(\.colorScheme, .dark)
    }
}

private struct SwitcherShield: UIViewRepresentable {
    func makeUIView(context: Context) -> ObserverView { ObserverView() }
    func updateUIView(_ uiView: ObserverView, context: Context) {}

    final class ObserverView: UIView {
        private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            blur.removeFromSuperview()
            guard let scene = window?.windowScene else { return }
            center.addObserver(self, selector: #selector(cover(_:)), name: UIScene.willDeactivateNotification, object: scene)
            center.addObserver(self, selector: #selector(reveal(_:)), name: UIScene.didActivateNotification, object: scene)
        }

        @objc private func cover(_ notification: Notification) {
            guard let window else { return }
            blur.frame = window.bounds
            blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            blur.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.25)
            window.addSubview(blur)
        }

        @objc private func reveal(_ notification: Notification) { blur.removeFromSuperview() }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
