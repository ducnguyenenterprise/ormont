import Foundation

/// A calendar day without a time zone: an expense made on the 3rd stays on the 3rd wherever it is read.
struct Day: Hashable, Sendable, Comparable, CustomStringConvertible {
  let year: Int
  let month: Int
  let day: Int

  init(year: Int, month: Int, day: Int) {
    self.year = year
    self.month = month
    self.day = day
  }

  init(_ date: Date, calendar: Calendar) {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    self.init(year: parts.year!, month: parts.month!, day: parts.day!)
  }

  /// Noon, so that a daylight saving change never moves the date to a neighbouring day.
  func date(in calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
  }

  func adding(_ component: Calendar.Component, _ value: Int, calendar: Calendar) -> Day {
    Day(calendar.date(byAdding: component, value: value, to: date(in: calendar))!, calendar: calendar)
  }

  func isSameMonth(as other: Day) -> Bool {
    year == other.year && month == other.month
  }

  static func < (lhs: Day, rhs: Day) -> Bool {
    (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
  }

  var description: String {
    String(format: "%04d-%02d-%02d", year, month, day)
  }
}

extension Calendar {
  /// Days are stored as Gregorian dates, so that they mean the same on every device. The time zone is
  /// the device's, and follows it when the person travels.
  static func gregorian(matching device: Calendar) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = device.locale
    calendar.timeZone = .autoupdatingCurrent
    return calendar
  }
}

extension Day: Codable {
  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let text = try container.decode(String.self)
    let parts = text.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a day: \(text)")
    }
    self.init(year: parts[0], month: parts[1], day: parts[2])
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(description)
  }
}
