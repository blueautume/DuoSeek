import CoreLocation
import SwiftUI

enum HotelBrand: String, Codable, CaseIterable, Identifiable {
  case atour, atourS, atourX, light, nature, savhe, other

  var id: String { rawValue }

  var name: String {
    switch self {
    case .atour: "亚朵酒店"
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
  let sourceName: String
  let sourceURL: String
  let fetchedAt: String
  let coverage: String
  let coordinateSystem: String
  let hotels: [Hotel]
}

struct HotelFilter: Equatable {
  var query = ""
  var city: String?
  var brand: HotelBrand?
  var favoritesOnly = false
  /// An empty set includes every brand. The legacy single-brand filter is
  /// retained for compatibility and is intersected when both are supplied.
  var brands: Set<HotelBrand> = []

  func matches(_ hotel: Hotel, favorites: Set<String>) -> Bool {
    if let city, hotel.city != city { return false }
    if let brand, hotel.brand != brand { return false }
    if !brands.isEmpty && !brands.contains(hotel.brand) { return false }
    if favoritesOnly && !favorites.contains(hotel.id) { return false }
    let terms = query.split(whereSeparator: \.isWhitespace)
    let text =
      "\(hotel.name) \(hotel.city) \(hotel.province ?? "") \(hotel.district ?? "") \(hotel.address) \(hotel.brand.name)"
    return terms.allSatisfy { text.localizedStandardContains(String($0)) }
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
