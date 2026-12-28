import Foundation

enum Demo {
    private static let calendar = Day.calendar(mondayFirst: true)
    static let date = calendar.date(from: DateComponents(year: 2026, month: 5, day: 24, hour: 16, minute: 30))!

    static func make(_ state: String) -> TankData {
        var data = TankData()
        guard state != "empty" else { return data }
        let owner = data.selectedID
        let types = [4, 3, 4, 5, 4, 3, 2, 4, 4, 1, 6, 3, 5, 4, 7]
        let foods = ["veg", "dairy", "coffee", "eatingOut", "spicy"]
        for i in (0...68).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -i, to: calendar.startOfDay(for: date)) else { continue }
            data.days.append(DayRecord(profileID: owner, day: CivilDay(day, calendar), water: 6 + i % 4,
                                       foods: [foods[i % 5], foods[(i + 2) % 5]],
                                       exercise: 20 + i % 4 * 5, sleep: 7 + Double(i % 3) / 2))
            if i >= 12 && (i.isMultiple(of: 6) || i.isMultiple(of: 11)) { continue }
            if state == "murky" && i < 5 { continue }
            let morning = day.addingTimeInterval(TimeInterval(7 * 3600 + (i * 37 + 48) % 110 * 60))
            data.logs.append(Entry(profileID: owner, date: morning, type: types[i % types.count],
                                   color: 1 + i % 3, amount: 2, minutes: 4 + i % 7,
                                   pain: i % 9 == 4 ? 2 : 0, bloating: i % 7 == 4, medicine: i % 15 == 5,
                                   detailsConfirmed: true))
            if i.isMultiple(of: 3) || i == 1 {
                let time = day.addingTimeInterval(TimeInterval((14 + (i % 7)) * 3600 + 900))
                data.logs.append(Entry(profileID: owner, date: time, type: types[(i + 2) % types.count],
                                       color: 1, amount: 2, minutes: 5, detailsConfirmed: true))
            }
        }
        return data
    }
}
