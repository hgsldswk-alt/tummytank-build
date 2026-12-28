import Foundation

let tankWidgetKind = "TummyTank"

enum AccessCache {
    private static let suite = UserDefaults(suiteName: TankStorage.group)
    static var unlocked: Bool {
        get { suite?.bool(forKey: "tankUnlocked") ?? false }
        set { suite?.set(newValue, forKey: "tankUnlocked") }
    }
}

extension TankData {
    func activeProfile(pro: Bool) -> Profile {
        pro ? current : profiles.first ?? current
    }

    @discardableResult
    mutating func reconcileSelection(wasPro: Bool, pro: Bool) -> Bool {
        let previous = activeProfile(pro: wasPro).id
        selectedID = pro ? previous : Self.ownerID
        return previous != selectedID
    }

    mutating func recordFromWidget(profileID: UUID, small: Bool, pro: Bool, now: Date) throws {
        guard (small || pro), activeProfile(pro: pro).id == profileID else {
            throw WidgetEntryError.stale
        }
        logs.append(Entry(profileID: profileID, date: now))
    }
}

enum WidgetEntryError: LocalizedError {
    case stale
    var errorDescription: String? { L("小组件已更新，请确认档案后再记。") }
}
