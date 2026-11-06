import Foundation

// Only the rule is portable. Windows are evaluated from one clock/calendar snapshot and never
// written into shelf mutations, so DST and a new local day cannot freeze a saved recipe.
nonisolated enum SmartShelfDateRule: String, Codable, CaseIterable, Sendable {
  case today
  case thisMonth
  case last30Days

  var title: String {
    switch self {
    case .today: "Today"
    case .thisMonth: "This month"
    case .last30Days: "Last 30 days"
    }
  }
}

nonisolated struct SmartShelfDateWindow: Hashable, Sendable {
  let start: Date
  let end: Date

  func contains(_ date: Date) -> Bool { date >= start && date < end }
}

nonisolated struct SmartShelfDateContext: Sendable {
  var now: Date = .now
  var calendar: Calendar = .current

  func window(for rule: SmartShelfDateRule) -> SmartShelfDateWindow? {
    guard now.timeIntervalSince1970.isFinite else { return nil }
    let today = calendar.startOfDay(for: now)
    guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
    switch rule {
    case .today: return .init(start: today, end: tomorrow)
    case .thisMonth:
      guard let month = calendar.dateInterval(of: .month, for: now) else { return nil }
      return .init(start: month.start, end: month.end)
    case .last30Days:
      guard let start = calendar.date(byAdding: .day, value: -29, to: today) else { return nil }
      return .init(start: start, end: tomorrow)
    }
  }

  func summary(for rule: SmartShelfDateRule) -> String {
    guard let window = window(for: rule) else { return "\(rule.title) — date range unavailable" }
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.dateStyle = .medium
    // Display the inclusive last day while filtering uses the exact exclusive upper bound.
    return "\(rule.title): \(formatter.string(from: window.start)) – \(formatter.string(from: window.end.addingTimeInterval(-1)))"
  }
}
