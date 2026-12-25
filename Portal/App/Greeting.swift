import Foundation

func portalGreeting(hour: Int) -> String {
    switch hour {
    case 4..<13: String(localized: "Buongiorno")
    case 13..<16: String(localized: "Buon pomeriggio")
    default: String(localized: "Buonasera")
    }
}

/// Gregorian, Monday first, names in the app's language: the calendar the history is grouped by.
func portalCalendar(timeZone: TimeZone = .current, locale: Locale = .autoupdatingCurrent) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = locale
    calendar.firstWeekday = 2
    calendar.timeZone = timeZone
    return calendar
}

/// History day heading: «Oggi», «Ieri», the weekday earlier this week, a date before that.
func historyDayTitle(_ day: Date, now: Date, calendar: Calendar) -> String {
    let ago = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: now)).day ?? 0
    switch ago {
    case 0: return String(localized: "Oggi")
    case 1: return String(localized: "Ieri")
    default:
        let style = Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
        let text =
            ago > 0 && calendar.isDate(day, equalTo: now, toGranularity: .weekOfYear)
            ? day.formatted(style.weekday(.wide))
            : calendar.isDate(day, equalTo: now, toGranularity: .year)
                ? day.formatted(style.weekday(.wide).day().month(.wide))
                : day.formatted(style.weekday(.wide).day().month(.wide).year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
