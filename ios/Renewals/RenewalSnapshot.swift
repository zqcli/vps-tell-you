import Foundation

enum RenewalRoute: String {
  case due = "vpstellyou://widget/due"
  case costs = "vpstellyou://widget/costs"

  var destination: String { self == .due ? "due" : "costs" }
}

struct RenewalSnapshot: Codable {
  static let kind = "com.zqcli.vpstellyou.renewals"
  static var file: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.zqcli.vpstellyou")?
      .appendingPathComponent("Library/Caches/renewals.json")
  }

  enum Language: String, Codable { case zh, en }

  struct Item: Codable {
    let date: String
    let projected: Bool?
    let amount: String?
  }

  struct Day: Codable {
    let date: String
    let due: Int
    let review: Int
    let amount: String?
    let items: [Item]
  }

  let locale: Language
  let days: [Day]

  // Dart sends civil dates. Interpret them in the user's time zone, even when
  // the system calendar is not Gregorian or the day is not 24 hours long.
  private static func dateFormatter() -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    formatter.calendar = calendar
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
  }

  static func decode(_ data: Data) -> Self? {
    guard let value = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
    let formatter = dateFormatter()
    func parse(_ date: String) -> Date? {
      guard let parsed = formatter.date(from: date), formatter.string(from: parsed) == date else {
        return nil
      }
      return parsed
    }
    var next: Date?
    for day in value.days {
      if let next, formatter.string(from: next) != day.date { return nil }
      guard let date = parse(day.date),
        day.due >= 0, day.review >= 0, day.items.count <= 3,
        day.items.allSatisfy({ parse($0.date) != nil })
      else { return nil }
      next = formatter.calendar.date(byAdding: .day, value: 1, to: date)
    }
    return value
  }

  func schedule(from now: Date) -> [(date: Date, day: Day?)] {
    let formatter = Self.dateFormatter()
    let today = formatter.string(from: now)
    guard let start = days.firstIndex(where: { $0.date == today }) else { return [(now, nil)] }

    var entries: [(Date, Day?)] = []
    var date = now
    for day in days[start...] {
      guard let next = formatter.calendar.dateInterval(of: .day, for: date)?.end else { break }
      entries.append((date, day))
      date = next
    }
    // Expire the last snapshot even if Runner never writes another one.
    entries.append((date, nil))
    return entries
  }
}
