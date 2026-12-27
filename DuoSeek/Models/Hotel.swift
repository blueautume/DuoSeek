import CoreLocation
import SwiftUI

enum HotelBrand: String, Codable, CaseIterable, Identifiable {
  case atour, ji, atourS, atourX, light, nature, savhe, other

  var id: String { rawValue }

  static func isHotelQuery(_ query: String) -> Bool {
    ["亚朵", "全季", "JI Hotel", "轻居", "萨和", "见野", "嘉邸"].contains {
      query.localizedStandardContains($0)
    }
  }

  var name: String {
    switch self {
    case .atour: "亚朵酒店"
    case .ji: "全季酒店"
    case .atourS: "亚朵 S"
    case .atourX: "亚朵 X"
    case .light: "轻居"
    case .nature: "亚朵见野"
    case .savhe: "萨和"
    case .other: "其他品牌"
    }
  }

  var shortName: String {
    switch self {
    case .atour: "亚朵"
    case .ji: "全季"
    case .atourS: "S"
    case .atourX: "X"
    case .light: "轻居"
    case .nature: "见野"
    case .savhe: "萨和"
    case .other: "朵"
    }
  }

  var color: Color {
    switch self {
    case .atour: Theme.forest
    case .ji: Color(red: 0.64, green: 0.38, blue: 0.07)
    case .atourS: Color(red: 0.47, green: 0.34, blue: 0.19)
    case .atourX: Color(red: 0.29, green: 0.37, blue: 0.47)
    case .light: Color(red: 0.63, green: 0.39, blue: 0.26)
    case .nature: Color(red: 0.36, green: 0.46, blue: 0.26)
    case .savhe: Color(red: 0.47, green: 0.35, blue: 0.42)
    case .other: .secondary
    }
  }
}

struct Hotel: Codable, Identifiable, Hashable {
  let id: String
  let name: String
  let brand: HotelBrand
  let city: String
  let address: String
  let latitude: Double
  let longitude: Double
  let province: String?
  let district: String?
  let phone: String?
  var phoneSource: String? = nil
  var listingSource: String? = nil

  var hasHistoricalPhone: Bool {
    phoneSource == "confirmed_local_match" || phoneSource == "historical_partial_match"
  }

  var bookingLabel: String {
    brand == .ji ? "前往华住会查询与预订" : "前往亚朵官方查询与预订"
  }

  var bookingURL: URL {
    guard brand == .ji else { return URL(string: "https://mobile.yaduo.com/atour/hotel")! }
    let home = URL(string: "https://hrewards.huazhu.com/hotel")!
    guard id.hasPrefix("ji:"), id.count > 3 else { return home }
    // Huazhu's room search expects local stay dates and the unmodified string ID.
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
    formatter.formatOptions = [.withFullDate]
    let today = Date()
    return home.appending(path: "detail").appending(queryItems: [
      URLQueryItem(name: "checkInDate", value: formatter.string(from: today)),
      URLQueryItem(name: "checkOutDate", value: formatter.string(from: today.addingTimeInterval(86_400))),
      URLQueryItem(name: "hotelId", value: String(id.dropFirst(3))),
    ])
  }

  var coordinate: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
  }

  var mapURL: URL {
    var parts = URLComponents(string: "https://maps.apple.com/")!
    parts.queryItems = [
      URLQueryItem(name: "ll", value: "\(latitude),\(longitude)"),
      URLQueryItem(name: "q", value: name),
    ]
    return parts.url!
  }

  var shareText: String { "\(name)\n\(address)\n\(mapURL.absoluteString)" }

  var telephoneURL: URL? {
    guard let phone else { return nil }
    // Use the first number when the source lists a switchboard and alternatives.
    let primary = phone.components(separatedBy: CharacterSet(charactersIn: "/,，;； ")).first ?? phone
    let digits = primary.filter { $0.isNumber || $0 == "+" }
    return digits.isEmpty ? nil : URL(string: "tel:\(digits)")
  }
}

struct HotelCatalog: Decodable {
  struct Source: Decodable, Identifiable {
    let id: String
    let sourceName: String
    let sourceURL: String
    let fetchedAt: String
    let hotelCount: Int
  }

  let sources: [Source]?
  let sourceName: String
  let sourceURL: String
  let fetchedAt: String
  let coverage: String
  let coordinateSystem: String
  let hotels: [Hotel]
}

struct HotelFilter: Equatable {
  var query: String {
    didSet { terms = Self.searchTerms(query) }
  }
  private var terms: [String]
  var city: String?
  var brand: HotelBrand?
  var favoritesOnly = false
  /// An empty set includes every brand. The legacy single-brand filter is
  /// retained for compatibility and is intersected when both are supplied.
  var brands: Set<HotelBrand> = []

  init(query: String = "", city: String? = nil, brand: HotelBrand? = nil,
       favoritesOnly: Bool = false, brands: Set<HotelBrand> = []) {
    self.query = query
    self.terms = Self.searchTerms(query)
    self.city = city
    self.brand = brand
    self.favoritesOnly = favoritesOnly
    self.brands = brands
  }

  private static func searchTerms(_ query: String) -> [String] {
    // Accept both “上海全季” and the official “全季上海…” word order.
    query.replacingOccurrences(of: "JI Hotel", with: "全季", options: .caseInsensitive)
      .replacingOccurrences(of: "全季酒店", with: "全季")
      .replacingOccurrences(of: "全季", with: " 全季 ")
      .split(whereSeparator: \.isWhitespace).map(String.init)
  }

  func matches(_ hotel: Hotel, favorites: Set<String>) -> Bool {
    if let city, hotel.city != city { return false }
    if let brand, hotel.brand != brand { return false }
    if !brands.isEmpty && !brands.contains(hotel.brand) { return false }
    if favoritesOnly && !favorites.contains(hotel.id) { return false }
    if terms.isEmpty { return true }
    if terms.contains("全季") && hotel.brand != .ji { return false }
    let text =
      "\(hotel.name) \(hotel.city) \(hotel.province ?? "") \(hotel.district ?? "") \(hotel.address) \(hotel.brand.name)"
    return terms.allSatisfy { text.localizedStandardContains($0) }
  }
}

enum Theme {
  static let forest = Color(red: 0.17, green: 0.32, blue: 0.28)
  #if os(macOS)
    static let paper = Color(nsColor: .windowBackgroundColor)
    static let canvas = Color(nsColor: .underPageBackgroundColor)
  #else
    static let paper = Color(uiColor: .systemBackground)
    static let canvas = Color(uiColor: .systemGroupedBackground)
  #endif
  static let ink = Color.primary
  static let sage = Color(red: 0.88, green: 0.92, blue: 0.87)
}
