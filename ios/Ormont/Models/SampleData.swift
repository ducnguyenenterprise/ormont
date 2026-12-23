import Foundation

/// An invented three months for "Explore with sample data". Amounts are in US cents.
enum SampleData {
  static let email = "sample@ormont.app"

  static let coffee = ExpenseCategory(
    id: UUID(uuid: (0x5A, 0x3F, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1)),
    name: "Coffee",
    symbol: "cup.and.saucer.fill",
    color: .brass
  )

  static func expenses(today: Day, calendar: Calendar, id: () -> UUID) -> [Expense] {
    history.enumerated().map { index, entry in
      let (daysAgo, title, amount, category, location, notes) = entry
      let day = today.adding(.day, -daysAgo, calendar: calendar)
      return Expense(
        id: id(),
        title: title,
        amountMinor: amount,
        day: day,
        categoryID: category,
        location: location,
        notes: notes,
        createdAt: day.date(in: calendar).addingTimeInterval(Double(-index))
      )
    }
  }

  private static var history: [(Int, String, Int64, ExpenseCategory.ID, String?, String?)] {
    [
      (0, "Morning flat white", 475, coffee.id, "Little Harbor Cafe", nil),
      (0, "Lunch with Mai", 1850, ExpenseCategory.food.id, "Saffron Table", "Split next time"),
      (1, "Metro card top-up", 2000, ExpenseCategory.transportation.id, "Central Station", nil),
      (2, "Weekly groceries", 6432, ExpenseCategory.food.id, "Greenfield Market", nil),
      (3, "Cinema night", 2400, ExpenseCategory.entertainment.id, "Orpheum", nil),
      (4, "Electricity bill", 7810, ExpenseCategory.utilities.id, nil, "Higher than usual"),
      (5, "Running shoes", 11900, ExpenseCategory.shopping.id, "Stride & Co", nil),
      (6, "Pharmacy", 1365, ExpenseCategory.health.id, "Corner Pharmacy", nil),
      (8, "Coffee beans", 1800, coffee.id, "Ridge Roasters", nil),
      (9, "Taxi home", 1420, ExpenseCategory.transportation.id, nil, nil),
      (11, "Dinner for two", 5890, ExpenseCategory.food.id, "Osteria Lume", nil),
      (13, "Internet", 4000, ExpenseCategory.utilities.id, nil, nil),
      (15, "Birthday gift", 3500, ExpenseCategory.shopping.id, "Paper & Pine", "For Linh"),
      (18, "Train to the coast", 4600, ExpenseCategory.travel.id, "North Terminal", nil),
      (19, "Guesthouse, two nights", 18400, ExpenseCategory.travel.id, "Seabreeze House", nil),
      (20, "Seafood lunch", 4275, ExpenseCategory.food.id, "Pier 9", nil),
      (23, "Weekly groceries", 5718, ExpenseCategory.food.id, "Greenfield Market", nil),
      (26, "Concert tickets", 9600, ExpenseCategory.entertainment.id, "Glasshouse Hall", nil),
      (29, "Dentist", 12000, ExpenseCategory.health.id, "Bright Dental", nil),
      (31, "Coffee with Sam", 920, coffee.id, "Little Harbor Cafe", nil),
      (33, "Weekly groceries", 6105, ExpenseCategory.food.id, "Greenfield Market", nil),
      (35, "Electricity bill", 6925, ExpenseCategory.utilities.id, nil, nil),
      (38, "Winter jacket", 15900, ExpenseCategory.shopping.id, "Northway", nil),
      (41, "Metro card top-up", 2000, ExpenseCategory.transportation.id, "Central Station", nil),
      (43, "Museum entry", 1600, ExpenseCategory.entertainment.id, "City Museum", nil),
      (46, "Team lunch", 2250, ExpenseCategory.food.id, "Saffron Table", nil),
      (49, "Internet", 4000, ExpenseCategory.utilities.id, nil, nil),
      (52, "Physiotherapy", 6500, ExpenseCategory.health.id, "Motion Clinic", nil),
      (55, "Desk lamp", 4200, ExpenseCategory.shopping.id, "Home & Hearth", nil),
      (58, "Airport transfer", 3200, ExpenseCategory.transportation.id, nil, nil),
      (60, "Flight to Da Nang", 13800, ExpenseCategory.travel.id, nil, "Booked for March"),
      (63, "Weekly groceries", 5390, ExpenseCategory.food.id, "Greenfield Market", nil),
      (66, "Streaming plan", 1299, ExpenseCategory.entertainment.id, nil, nil),
      (70, "Water bill", 2850, ExpenseCategory.utilities.id, nil, nil),
      (74, "Coffee beans", 1800, coffee.id, "Ridge Roasters", nil),
      (78, "Bicycle service", 3800, ExpenseCategory.transportation.id, "Spoke Cycles", nil),
      (82, "Weekly groceries", 6644, ExpenseCategory.food.id, "Greenfield Market", nil),
      (86, "Cookbook", 2900, ExpenseCategory.shopping.id, "Paper & Pine", nil),
    ]
  }
}
