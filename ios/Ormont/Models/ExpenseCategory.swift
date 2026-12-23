import Foundation

struct ExpenseCategory: Equatable, Identifiable, Codable, Sendable {
  let id: UUID
  var name: String
  var symbol: String
  var color: CategoryColor

  /// Presets ship with the app and cannot be changed, so they are neither stored nor synced.
  var isPreset: Bool { Self.presets.contains { $0.id == id } }
}

enum CategoryColor: String, CaseIterable, Codable, Sendable {
  case brass, terracotta, rose, plum, slate, teal, sage, graphite
}

extension ExpenseCategory {
  static let food = preset(1, "Food", "fork.knife", .terracotta)
  static let transportation = preset(2, "Transportation", "car.fill", .slate)
  static let entertainment = preset(3, "Entertainment", "film.fill", .plum)
  static let utilities = preset(4, "Utilities", "bolt.fill", .brass)
  static let shopping = preset(5, "Shopping", "bag.fill", .rose)
  static let health = preset(6, "Health", "cross.case.fill", .sage)
  static let travel = preset(7, "Travel", "airplane", .teal)
  static let other = preset(8, "Other", "square.grid.2x2.fill", .graphite)

  static let presets = [food, transportation, entertainment, utilities, shopping, health, travel, other]

  /// Each with the name VoiceOver reads.
  static let symbolChoices: [(symbol: String, name: String)] = [
    ("tag.fill", "Tag"), ("cup.and.saucer.fill", "Cup"), ("cart.fill", "Cart"), ("house.fill", "House"),
    ("gift.fill", "Gift"), ("book.fill", "Book"), ("graduationcap.fill", "Graduation cap"),
    ("pawprint.fill", "Paw"), ("dumbbell.fill", "Dumbbell"), ("leaf.fill", "Leaf"),
    ("gamecontroller.fill", "Game controller"), ("music.note", "Music"), ("camera.fill", "Camera"),
    ("wrench.and.screwdriver.fill", "Tools"), ("stroller.fill", "Stroller"), ("tshirt.fill", "T-shirt"),
    ("scissors", "Scissors"), ("heart.fill", "Heart"),
  ]

  private static func preset(_ number: UInt8, _ name: String, _ symbol: String, _ color: CategoryColor) -> Self {
    let id = UUID(uuid: (0x0C, 0xA7, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number))
    return ExpenseCategory(id: id, name: name, symbol: symbol, color: color)
  }
}

extension ExpenseCategory {
  static let nameLimit = 30

  /// Names are unique ignoring case, across presets and the ones a person made.
  static func nameMessage(_ name: String, others: [ExpenseCategory]) -> String? {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty { return "Give the category a name." }
    if name.count > nameLimit { return "Keep the name to \(nameLimit) characters." }
    if (presets + others).contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
      return "You already have a category called \(name)."
    }
    return nil
  }
}

extension [ExpenseCategory] {
  /// An expense can arrive by sync before its category does; it shows as Other until then.
  func category(for id: ExpenseCategory.ID) -> ExpenseCategory {
    first { $0.id == id } ?? .other
  }
}
