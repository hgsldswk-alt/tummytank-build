import AppIntents
import Foundation
import WidgetKit

struct AddVisit: AppIntent {
    static var title: LocalizedStringResource = "记一下"
    static var openAppWhenRun = false
    static var isDiscoverable: Bool { false }

    @Parameter(title: "档案") var identifier: String
    @Parameter(title: "小号组件") var small: Bool

    init() {}

    init(profileID: UUID, small: Bool) {
        self.identifier = profileID.uuidString
        self.small = small
    }

    func perform() async throws -> some IntentResult {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        let pro = AccessCache.unlocked
        guard let id = UUID(uuidString: identifier) else { throw WidgetEntryError.stale }
        try TankStorage.update { data in
            try data.recordFromWidget(profileID: id, small: small, pro: pro, now: Date())
        }
        return .result()
    }
}
