import Foundation

enum Clarity: Equatable {
    case clear, hazy, murky
}

struct TankMember: Equatable {
    let recordID: UUID?
    let species: Int
}

struct TankMetrics: Equatable {
    private(set) var today = 0
    private(set) var streak = 0
    private(set) var last: Date?
    private(set) var clarity = Clarity.clear
    private(set) var members: [TankMember] = []
    var species: [Int] { members.map(\.species) }
    private(set) var unlocked: Set<Int> = []
    private(set) var creatures: [UUID: Int] = [:]

    static func water(last: Date?, now: Date, calendar: Calendar) -> Clarity {
        guard let last else { return .clear }
        switch Day.distance(last, now, calendar) {
        case 4...: return .murky
        case 2...3: return .hazy
        default: return .clear
        }
    }

    static func creature(type: Int, streak: Int, ordinal: Int, day: Date,
                         calendar: Calendar, pro: Bool) -> Int {
        if pro && ordinal == 1 {
            let parts = calendar.dateComponents([.month, .day], from: day)
            if parts.month == 1 && parts.day == 1 { return 22 }
            if parts.month == 12 && parts.day == 25 { return 23 }
            if streak > 0 && streak.isMultiple(of: 14) { return 21 }
            if streak > 0 && streak.isMultiple(of: 7) { return 20 }
        }
        let base = (max(1, min(7, type)) + 3) % 7
        let pool = pro ? 20 : 8
        let run = (max(1, streak) - 1) % pool
        let visit = (max(1, ordinal) - 1) % pool
        return (base + 3 * run + 7 * visit) % pool
    }

    static func evaluate(_ entries: [Entry], now: Date, calendar: Calendar, pro: Bool) -> Self {
        let sorted = entries.filter { $0.date <= now }.sorted { $0.date < $1.date }
        var result = Self()
        var lastDay: CivilDay?
        var ordinal = 0
        let firstVisible = max(0, sorted.count - 30)
        for (index, entry) in sorted.enumerated() {
            let day = CivilDay(entry.date, calendar)
            if day != lastDay {
                let consecutive = lastDay.map { $0.distance(to: day) == 1 } ?? false
                result.streak = consecutive ? result.streak + 1 : 1
                lastDay = day
                ordinal = 0
            }
            ordinal += 1
            let kind = creature(type: entry.type, streak: result.streak, ordinal: ordinal,
                                day: entry.date, calendar: calendar, pro: pro)
            result.creatures[entry.id] = kind
            result.unlocked.insert(kind)
            if index >= firstVisible {
                result.members.append(TankMember(recordID: entry.id, species: kind))
            }
        }
        result.last = sorted.last?.date
        result.clarity = water(last: result.last, now: now, calendar: calendar)
        if lastDay == CivilDay(now, calendar) { result.today = ordinal }
        if result.clarity != .clear { result.streak = 0 }
        return result
    }
}

struct FoodComparison: Equatable {
    var tag: String
    var withDays: Int
    var withCount: Int
    var withoutDays: Int
    var withoutCount: Int
}

struct TankStats: Equatable {
    private(set) var total = 0
    private(set) var dates: [Date] = []
    private(set) var counts: [Int] = []
    private(set) var intervals: [Int] = []
    private(set) var types = Array(repeating: 0, count: 7)
    private(set) var unconfirmedCount = 0
    private(set) var hours = Array(repeating: 0, count: 24)
    private(set) var painCount = 0
    private(set) var medicineCount = 0
    private(set) var foods: [FoodComparison] = []

    var meanInterval: Double? {
        intervals.isEmpty ? nil : Double(intervals.reduce(0, +)) / Double(intervals.count)
    }

    static func evaluate(_ entries: [Entry], days: [DayRecord], from: Date, through: Date,
                         calendar: Calendar, now: Date = Date()) -> Self {
        var result = Self()
        let first = CivilDay(from, calendar)
        let last = CivilDay(through, calendar)
        guard first <= last else { return result }
        var totals: [CivilDay: Int] = [:]
        for entry in entries where entry.date <= now {
            let day = CivilDay(entry.date, calendar)
            guard first <= day, day <= last else { continue }
            result.total += 1
            totals[day, default: 0] += 1
            let hour = calendar.component(.hour, from: entry.date)
            if result.hours.indices.contains(hour) { result.hours[hour] += 1 }
            guard entry.detailsConfirmed else {
                result.unconfirmedCount += 1
                continue
            }
            if (1...7).contains(entry.type) { result.types[entry.type - 1] += 1 }
            if entry.pain > 0 { result.painCount += 1 }
            if entry.medicine { result.medicineCount += 1 }
        }
        var day = first
        var previous: CivilDay?
        while day <= last {
            let count = totals[day, default: 0]
            result.dates.append(day.date(in: calendar))
            result.counts.append(count)
            if count > 0 {
                if let previous { result.intervals.append(previous.distance(to: day)) }
                previous = day
            }
            let next = day.adding(days: 1)
            guard next > day else { break }
            day = next
        }
        result.foods = compare(days, from: first, through: last, totals: totals)
        return result
    }

    private static func compare(_ days: [DayRecord], from: CivilDay, through: CivilDay,
                                totals: [CivilDay: Int]) -> [FoodComparison] {
        var observed: [CivilDay: Set<String>] = [:]
        for item in days where !item.foods.isEmpty {
            guard item.day >= from, item.day < through else { continue }
            observed[item.day, default: []].formUnion(item.foods)
        }
        var samples = 0
        var visits = 0
        var taggedDays: [String: Int] = [:]
        var taggedCounts: [String: Int] = [:]
        for (day, tags) in observed {
            let count = totals[day.adding(days: 1), default: 0]
            samples += 1
            visits += count
            for tag in tags {
                taggedDays[tag, default: 0] += 1
                taggedCounts[tag, default: 0] += count
            }
        }
        return taggedDays.keys.sorted().map { tag in
            let days = taggedDays[tag, default: 0]
            let count = taggedCounts[tag, default: 0]
            return FoodComparison(tag: tag, withDays: days, withCount: count,
                                  withoutDays: samples - days, withoutCount: visits - count)
        }
    }
}
