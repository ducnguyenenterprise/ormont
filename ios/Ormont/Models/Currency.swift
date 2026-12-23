/// The one currency an account records its expenses in.
enum Currency: String, CaseIterable, Codable, Sendable, Identifiable {
  case vnd = "VND"
  case usd = "USD"
  case eur = "EUR"
  case jpy = "JPY"
  case gbp = "GBP"

  var id: Self { self }
  var code: String { rawValue }

  var fractionDigits: Int {
    switch self {
    case .vnd, .jpy: 0
    case .usd, .eur, .gbp: 2
    }
  }

  var name: String {
    switch self {
    case .vnd: "Vietnamese dong"
    case .usd: "US dollar"
    case .eur: "Euro"
    case .jpy: "Japanese yen"
    case .gbp: "Pound sterling"
    }
  }
}
