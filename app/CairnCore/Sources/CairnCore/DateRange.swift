import Foundation

/// Turns the periods and dates a question names into ranges of time.
struct DateRange {
    /// The person's calendar: it decides where days and weeks begin.
    let calendar: Calendar
    let now: Date

    func range(of period: NoteLookupTool.Period) -> Range<Date> {
        switch period {
        case .today: unit(.day, back: 0)
        case .yesterday: unit(.day, back: 1)
        case .thisWeek: unit(.weekOfYear, back: 0)
        case .lastWeek: unit(.weekOfYear, back: 1)
        case .thisMonth: unit(.month, back: 0)
        case .lastMonth: unit(.month, back: 1)
        }
    }

    /// From the start of `first` to the end of `last`, either of which may be
    /// left out. `nil` when one isn't a yyyy-MM-dd date.
    func range(from first: String?, to last: String?) -> Range<Date>? {
        var start = Date.distantPast
        var end = Date.distantFuture
        let (first, last) = (Self.given(first), Self.given(last))
        var days: [Date] = []
        for text in [first, last].compactMap(\.self) {
            guard let day = formatter("yyyy-MM-dd").date(from: text) else { return nil }
            days.append(day)
        }
        if first != nil, last != nil {
            // The model sometimes gives the two the wrong way round.
            days.sort()
        }
        if first != nil {
            start = days[0]
        }
        if last != nil, let day = days.last {
            end = calendar.dateInterval(of: .day, for: day)?.end ?? day
        }
        return start..<max(start, end)
    }

    /// A date as the model reads it, such as "Friday 2026-12-11".
    func written(_ date: Date) -> String {
        formatter("EEEE yyyy-MM-dd").string(from: date)
    }

    private func unit(_ component: Calendar.Component, back: Int) -> Range<Date> {
        guard let day = calendar.date(byAdding: component, value: -back, to: now),
              let interval = calendar.dateInterval(of: component, for: day)
        else { return Date.distantPast..<Date.distantFuture }
        return interval.start..<interval.end
    }

    /// Dates are always Gregorian, whatever calendar the person uses.
    private func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.isLenient = false
        formatter.dateFormat = format
        return formatter
    }

    private static func given(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ["", "none", "null"].contains(trimmed.lowercased()) ? nil : trimmed
    }
}
