import StoreKit
import SwiftUI

extension TankStore {
    static let unlockID = "com.hgsldswk.tummytank.unlock"

    func listenForPurchases() async {
        guard demo == nil else { return }
        for await result in StoreKit.Transaction.updates {
            guard !Task.isCancelled else { return }
            if case .verified(let transaction) = result, transaction.productID == Self.unlockID {
                await refreshEntitlements()
                await transaction.finish()
            }
        }
    }

    func refreshEntitlements() async {
        guard demo == nil else { return }
        var unlocked = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.unlockID,
               transaction.productType == .nonConsumable, transaction.revocationDate == nil {
                unlocked = true
            }
        }
        if unlocked != pro { setPro(unlocked) }
    }

    func loadPrice() async {
        guard demo == nil, product == nil else { return }
        do {
            product = try await Product.products(for: [Self.unlockID]).first { $0.type == .nonConsumable }
        } catch { product = nil }
        if product == nil { purchaseMessage = L("暂时无法读取价格，请稍后重试。") }
    }

    func purchase(restore: Bool) async {
        guard !purchasing, demo == nil else { return }
        purchasing = true
        purchaseMessage = nil
        defer { purchasing = false }
        do {
            if restore {
                try await AppStore.sync()
                await refreshEntitlements()
                purchaseMessage = pro ? L("购买已恢复") : L("没有找到可恢复的购买。")
                return
            }
            await loadPrice()
            guard let product else { return }
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                guard transaction.productID == Self.unlockID, transaction.productType == .nonConsumable,
                      transaction.revocationDate == nil else {
                    purchaseMessage = L("购买验证失败，请稍后恢复购买。")
                    return
                }
                setPro(true)
                await transaction.finish()
            case .success(.unverified(_, _)):
                purchaseMessage = L("购买验证失败，请稍后恢复购买。")
            case .pending:
                purchaseMessage = L("正在等待购买批准。")
            case .userCancelled: break
            @unknown default: purchaseMessage = L("请稍后再试。")
            }
        } catch { purchaseMessage = L("无法完成购买或恢复，请稍后重试。") }
    }
}

struct PaywallView: View {
    @EnvironmentObject private var store: TankStore
    @Environment(\.dismiss) private var dismiss

    private var price: String {
        if store.demo != nil { return "US$3.99" }
        return store.product?.displayPrice ?? L("查看价格")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 15) {
                        Text(L("把整片海带回家"))
                            .font(.system(.title, design: .rounded, weight: .heavy))
                            .multilineTextAlignment(.center).foregroundStyle(Color.abyss)
                        TankView(species: [8, 7, 12, 5, 13, 20, 0, 2, 3], theme: 5, clarity: .clear,
                                 still: store.demo != nil)
                            .aspectRatio(1.6, contentMode: .fit)
                            .frame(maxWidth: 400).accessibilityHidden(true)
                        benefits
                        Button { Task { await store.purchase(restore: false) } } label: {
                            Text(F("一次买断 · %@", price)).multilineTextAlignment(.center)
                        }
                        .buttonStyle(OceanButton())
                        .disabled(store.purchasing || store.demo != nil)
                        .accessibilityIdentifier("unlock")
                        Text(L("永久使用，无订阅")).font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.abyss)
                    }
                    .tankCard()
                    VStack(spacing: 7) {
                        Text(L("免费版含无限记录、8 种伙伴、1 个主题、月历、近 7 天统计、小号组件、备份和 CSV 导出。"))
                            .font(.footnote).foregroundStyle(.secondary)
                        Button(L("恢复购买")) { Task { await store.purchase(restore: true) } }
                            .frame(minHeight: 44)
                            .disabled(store.purchasing || store.demo != nil)
                        if store.purchasing { ProgressView() }
                        if let message = store.purchaseMessage { Text(message).font(.footnote) }
                    }
                    .frame(maxWidth: .infinity).tankCard()
                }.frame(maxWidth: 530).padding(18).frame(maxWidth: .infinity)
            }.tankPage()
            .navigationTitle(L("高级版")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                        .accessibilityLabel(L("关闭")).accessibilityIdentifier("closePaywall")
                }
            }
        }
        .task {
            store.purchaseMessage = nil
            await store.loadPrice()
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                CreatureView(species: 0).frame(width: 26, height: 26).accessibilityHidden(true)
                Text(L("全部 24 种伙伴与 6 款鱼缸主题"))
            }
            benefit("rectangle.stack.fill", L("中号桌面组件和两款锁屏组件"))
            benefit("person.2.fill", L("最多 5 个独立档案"))
            benefit("chart.bar.fill", L("月度和年度统计、PDF 报告"))
            benefit("lock.fill", L("应用锁与低调图标"))
        }
        .font(.subheadline.weight(.medium)).foregroundStyle(Color.abyss)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func benefit(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 26).foregroundStyle(Color.ocean)
            Text(title)
        }
    }
}
