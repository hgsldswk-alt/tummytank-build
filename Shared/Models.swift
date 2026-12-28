import Foundation

enum Day {
    static func calendar(mondayFirst: Bool, zone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.timeZone = zone
        calendar.firstWeekday = mondayFirst ? 2 : 1
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    static func key(_ date: Date, _ calendar: Calendar) -> String {
        CivilDay(date, calendar).key
    }

    static func distance(_ first: Date, _ last: Date, _ calendar: Calendar) -> Int {
        CivilDay(first, calendar).distance(to: CivilDay(last, calendar))
    }
}

struct CivilDay: Hashable, Comparable, Codable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ date: Date, _ calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0)
    }

    static func < (left: Self, right: Self) -> Bool {
        (left.year, left.month, left.day) < (right.year, right.month, right.day)
    }

    var key: String { String(format: "%04d-%02d-%02d", year, month, day) }

    private static let utc = Day.calendar(mondayFirst: true, zone: TimeZone(secondsFromGMT: 0)!)

    var isValid: Bool {
        (1...9999).contains(year) && (1...12).contains(month) && (1...31).contains(day)
            && CivilDay(date(in: Self.utc), Self.utc) == self
    }

    func date(in calendar: Calendar) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: 12)
        guard let noon = calendar.date(from: parts) else { return .distantPast }
        return calendar.startOfDay(for: noon)
    }

    func distance(to other: Self) -> Int {
        Self.utc.dateComponents([.day], from: date(in: Self.utc), to: other.date(in: Self.utc)).day ?? 0
    }

    func adding(days: Int) -> Self {
        guard let next = Self.utc.date(byAdding: .day, value: days, to: date(in: Self.utc)) else { return self }
        return CivilDay(next, Self.utc)
    }
}

struct Profile: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
}

struct Entry: Identifiable, Hashable, Codable {
    var id = UUID()
    var profileID: UUID
    var date: Date
    var type = 4
    var color = 0
    var amount = 0
    var minutes = 0
    var pain = 0
    var bloating = false
    var medicine = false
    var note = ""
    var detailsConfirmed = false
}

struct DayRecord: Identifiable, Hashable, Codable {
    static let foodKeys = ["veg", "dairy", "spicy", "coffee", "alcohol", "eatingOut"]

    var profileID: UUID
    var day: CivilDay
    var water = 0
    var foods: [String] = []
    var exercise = 0
    var sleep = 0.0
    var id = UUID()
}

struct Settings: Equatable, Codable {
    var theme = 0
    var mondayFirst = true
    var locked = false
    var quiet = false
    var logReminder: Int? = nil
    var waterReminder: Int? = nil
}

struct TankData: Equatable, Codable {
    static let ownerID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))

    var profiles = [Profile(id: TankData.ownerID, name: "")]
    var selectedID = TankData.ownerID
    var logs: [Entry] = []
    var days: [DayRecord] = []
    var settings = Settings()
    var customFoods: [UUID: [String]] = [:]
    var version = 1
    var revision = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    var current: Profile {
        profiles.first { $0.id == selectedID } ?? profiles.first ?? Profile(id: TankData.ownerID, name: "")
    }

    var calendar: Calendar { Day.calendar(mondayFirst: settings.mondayFirst) }

    func entries(for id: UUID) -> [Entry] {
        logs.filter { $0.profileID == id }.sorted { $0.date < $1.date }
    }
}
