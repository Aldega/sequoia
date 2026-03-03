import Foundation

struct LocalDay {
    let date: Date
    let calendar: Calendar
    let timeZone: TimeZone

    init(date: Date, timeZone: TimeZone = .current, calendar: Calendar = .current) {
        self.date = date
        var cal = calendar
        cal.timeZone = timeZone
        self.calendar = cal
        self.timeZone = timeZone
    }

    var start: Date { calendar.startOfDay(for: date) }

    var end: Date {
        calendar.date(byAdding: .day, value: 1, to: start)!
    }

    var dayKey: Int {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return y * 10000 + m * 100 + d
    }

    func contains(_ t: Date) -> Bool {
        t >= start && t < end
    }
}

extension Date {
    func hhmm() -> String {
        let f = DateFormatter()
        f.locale = .current
        f.timeZone = .current
        f.dateFormat = "HH:mm"
        return f.string(from: self)
    }

    func yyyyMMdd() -> String {
        let f = DateFormatter()
        f.locale = .current
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: self)
    }
}
