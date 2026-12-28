import BackgroundTasks
import Foundation
import UserNotifications

enum Maintenance {
    static let identifier = "com.hgsldswk.tummytank.daily"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Calendar.current.dateInterval(of: .day, for: Date())?.end
        try? BGTaskScheduler.shared.submit(request)
    }

    static func run() async {
        schedule()
        try? TankStorage.snapshot()
    }
}

enum Reminders {
    struct Result {
        let denied: Bool
        let failures: [String]
    }

    static func refresh(_ settings: Settings) async throws -> Result {
        try Task.checkCancellation()
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        try Task.checkCancellation()
        let permitted = [UNAuthorizationStatus.authorized, .provisional, .ephemeral].contains(status)
        let plans = [(id: "daily.log", minute: settings.logReminder, label: L("提醒记录"), message: L("来看看今天的鱼缸吧。")),
                     (id: "daily.water", minute: settings.waterReminder, label: L("提醒喝水"), message: L("该喝杯水了。"))]
        let disabled = plans.filter { !permitted || $0.minute == nil }.map { $0.id }
        if !disabled.isEmpty { center.removePendingNotificationRequests(withIdentifiers: disabled) }
        var failed = Set<String>()
        for plan in plans {
            try Task.checkCancellation()
            guard permitted, let minute = plan.minute else { continue }
            let content = UNMutableNotificationContent()
            content.title = L("鱼缸")
            content.body = plan.message
            content.sound = .default
            let parts = DateComponents(hour: minute / 60, minute: minute % 60)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)
            do {
                try await center.add(UNNotificationRequest(identifier: plan.id, content: content, trigger: trigger))
            } catch { failed.insert(plan.id) }
        }
        try Task.checkCancellation()
        let pending = await center.pendingNotificationRequests()
        for plan in plans {
            let request = pending.first { $0.identifier == plan.id }
            if permitted, let minute = plan.minute {
                guard let trigger = request?.trigger as? UNCalendarNotificationTrigger, trigger.repeats,
                      trigger.dateComponents.hour == minute / 60,
                      trigger.dateComponents.minute == minute % 60 else {
                    failed.insert(plan.id)
                    continue
                }
            } else if request != nil { failed.insert(plan.id) }
        }
        return Result(denied: status == .denied, failures: plans.filter { failed.contains($0.id) }.map { $0.label })
    }
}
